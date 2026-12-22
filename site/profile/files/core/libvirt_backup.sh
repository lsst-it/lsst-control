#!/bin/bash
#
# This file is managed by Puppet (profile::core::libvirt_backup).
#
# Prepares libvirt VMs for a consistent restic backup.
#
#   libvirt-backup freeze
#     1. Dumps the definitions of every domain, network and storage pool to
#        /var/lib/libvirt-backup/xml (taken before any overlay exists, so
#        these files point at the real disk images and are what to restore).
#     2. For every running VM, takes an external disk-only snapshot
#        (quiesced through qemu-guest-agent when the guest runs it,
#        crash-consistent otherwise). The VM then writes to a temporary
#        overlay "<image>.restic-overlay" and the original image stays
#        unchanged while restic reads it.
#
#   libvirt-backup thaw
#     Merges each overlay back into its image (virsh blockcommit --pivot)
#     and deletes it. Safe to run any number of times: it only acts on what
#     the state file still lists. Runs after the backup, and again from
#     ExecStopPost so it also runs when the backup fails.
#
# If thaw cannot merge an overlay (for instance the VM was shut down during
# the backup), the overlay is kept, the entry stays in the state file and
# thaw exits non-zero. To fix such a VM by hand while it is shut off:
#   qemu-img commit <image>.restic-overlay
#   virsh edit <vm>        # point the disk <source file=...> back to <image>
#   rm <image>.restic-overlay
# then remove its line from /var/lib/libvirt-backup/overlays.

set -euo pipefail

STATE_DIR=/var/lib/libvirt-backup
STATE_FILE="${STATE_DIR}/overlays"
XML_DIR="${STATE_DIR}/xml"
SUFFIX=.restic-overlay

export LIBVIRT_DEFAULT_URI=qemu:///system

log() {
  echo "libvirt-backup: $*" >&2
}

usage() {
  echo "usage: $0 {freeze|thaw}" >&2
  exit 2
}

dump_definitions() {
  local name

  rm -rf "$XML_DIR"
  mkdir -p "${XML_DIR}/domains" "${XML_DIR}/networks" "${XML_DIR}/pools"

  while read -r name; do
    [[ -n $name ]] || continue
    virsh dumpxml --inactive --security-info "$name" >"${XML_DIR}/domains/${name}.xml"
  done < <(virsh list --all --name)

  while read -r name; do
    [[ -n $name ]] || continue
    virsh net-dumpxml --inactive "$name" >"${XML_DIR}/networks/${name}.xml"
  done < <(virsh net-list --all --name)

  while read -r name; do
    [[ -n $name ]] || continue
    virsh pool-dumpxml --inactive "$name" >"${XML_DIR}/pools/${name}.xml"
  done < <(virsh pool-list --all --name)
}

# print "<target>\t<source>" for each file-backed disk of a domain
file_disks() {
  local type device target source

  virsh domblklist "$1" --details | while read -r type device target source; do
    [[ $type == file && $device == disk ]] || continue
    [[ -n $source && $source != - ]] || continue
    printf '%s\t%s\n' "$target" "$source"
  done
}

# print the current source of one disk target of a domain
disk_source() {
  local type device target source

  virsh domblklist "$1" --details 2>/dev/null | while read -r type device target source; do
    if [[ $target == "$2" ]]; then
      printf '%s\n' "$source"
    fi
  done
}

snapshot_domain() {
  local domain=$1
  local target source overlay
  local -a specs=() entries=() quiesce=()
  local -A snapshotted=()

  while IFS=$'\t' read -r target source; do
    overlay="${source}${SUFFIX}"
    if [[ -e $overlay ]]; then
      log "ERROR: ${overlay} already exists, refusing to overwrite it"
      return 1
    fi
    specs+=(--diskspec "${target},snapshot=external,file=${overlay}")
    entries+=("$(printf '%s\t%s\t%s\t%s' "$domain" "$target" "$source" "$overlay")")
    snapshotted[$target]=1
  done < <(file_disks "$domain")

  if [[ ${#entries[@]} -eq 0 ]]; then
    log "${domain}: no file-backed disks, skipping"
    return 0
  fi

  # any other disk (block device, network, cdrom) is left out of the snapshot
  while read -r _ _ target _; do
    [[ -n $target && $target != Target && $target != -* ]] || continue
    if [[ -z ${snapshotted[$target]:-} ]]; then
      specs+=(--diskspec "${target},snapshot=no")
    fi
  done < <(virsh domblklist "$domain" --details)

  if virsh qemu-agent-command "$domain" '{"execute":"guest-ping"}' >/dev/null 2>&1; then
    quiesce=(--quiesce)
  else
    log "WARNING: ${domain}: qemu-guest-agent not responding, snapshot will be crash-consistent"
  fi

  local name
  name="restic-$(date +%Y%m%dT%H%M%S)"
  if ! virsh snapshot-create-as --domain "$domain" --name "$name" \
    --disk-only --atomic --no-metadata "${quiesce[@]}" "${specs[@]}" >/dev/null; then
    if [[ ${#quiesce[@]} -eq 0 ]]; then
      log "ERROR: ${domain}: snapshot failed"
      return 1
    fi
    log "WARNING: ${domain}: quiesced snapshot failed, retrying crash-consistent"
    virsh snapshot-create-as --domain "$domain" --name "$name" \
      --disk-only --atomic --no-metadata "${specs[@]}" >/dev/null
  fi

  printf '%s\n' "${entries[@]}" >>"$STATE_FILE"
  log "${domain}: ${#entries[@]} disk(s) moved to overlays"
}

freeze() {
  local domain

  mkdir -p "$STATE_DIR"
  chmod 0700 "$STATE_DIR"

  if [[ -s $STATE_FILE ]]; then
    log "overlays left over from an earlier run, merging them first"
    thaw
  fi
  : >"$STATE_FILE"

  dump_definitions

  while read -r domain; do
    [[ -n $domain ]] || continue
    snapshot_domain "$domain"
  done < <(virsh list --name --state-running)
}

thaw() {
  local domain target base overlay current state rc=0
  local -a remaining=()

  [[ -s $STATE_FILE ]] || return 0

  # fd 3, so that virsh cannot read the state file from stdin
  while IFS=$'\t' read -r domain target base overlay <&3; do
    [[ -n $domain ]] || continue
    current=$(disk_source "$domain" "$target" || true)

    if [[ $current == "$overlay" ]]; then
      state=$(virsh domstate "$domain" 2>/dev/null || echo missing)
      case $state in
        running | paused | idle)
          if ! virsh blockcommit "$domain" "$target" --active --pivot --wait --verbose; then
            log "ERROR: ${domain} ${target}: blockcommit failed, overlay ${overlay} kept"
            remaining+=("$(printf '%s\t%s\t%s\t%s' "$domain" "$target" "$base" "$overlay")")
            rc=1
            continue
          fi
          ;;
        *)
          log "ERROR: ${domain} is '${state}' while ${target} still uses ${overlay}; merge it by hand (see the top of $0)"
          remaining+=("$(printf '%s\t%s\t%s\t%s' "$domain" "$target" "$base" "$overlay")")
          rc=1
          continue
          ;;
      esac
    elif [[ $current != "$base" ]]; then
      log "ERROR: ${domain} ${target} uses '${current}', expected ${base} or ${overlay}; overlay kept"
      remaining+=("$(printf '%s\t%s\t%s\t%s' "$domain" "$target" "$base" "$overlay")")
      rc=1
      continue
    fi

    rm -f -- "$overlay"
    log "${domain} ${target}: merged back into ${base}"
  done 3<"$STATE_FILE"

  if [[ ${#remaining[@]} -gt 0 ]]; then
    printf '%s\n' "${remaining[@]}" >"$STATE_FILE"
  else
    : >"$STATE_FILE"
  fi

  return $rc
}

[[ $# -eq 1 ]] || usage
case $1 in
  freeze) freeze ;;
  thaw) thaw ;;
  *) usage ;;
esac
