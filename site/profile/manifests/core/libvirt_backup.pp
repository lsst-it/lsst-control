# @summary
#   Weekly restic backup of a libvirt hypervisor, VM disk images included, to
#   the chango S3 object store.
#
#   Before each backup, running VMs are moved onto temporary qcow2 overlays
#   (external disk-only snapshots, quiesced through qemu-guest-agent when
#   possible) so their disk images do not change while restic reads them.
#   After the backup the overlays are merged back. The merge also runs from
#   ExecStopPost, so it happens even when the backup fails. Old snapshots are
#   forgotten and pruned only after a backup has succeeded.
#
#   This uses its own restic repository ("chango") with its own endpoint and
#   credentials; the global restic::* settings used by other roles are not
#   changed.
#
#   Does nothing unless `enable` is true, so the class can be listed in a
#   role and turned on per host.
#
#   To restore a VM: `restic restore` its disk image(s) from /vm, and its
#   definition from /var/lib/libvirt-backup/xml/domains/<vm>.xml (dumped
#   before the overlays were created, so it points at the real images), then
#   `virsh define` it.
#
# @param enable
#   Whether to back up this host.
#
# @param id
#   S3 access key id for chango. Required when enable is true.
#
# @param key
#   S3 secret access key for chango. Required when enable is true.
#
# @param password
#   Password of the restic repository. Required when enable is true.
#
# @param host
#   S3 endpoint of chango, without the scheme (https is used).
#
# @param bucket
#   Bucket, and path inside it, of this host's restic repository.
#
# @param backup_timer
#   systemd OnCalendar expression of when the backup runs.
#
# @param backup_path
#   Paths to back up.
#
# @param backup_flags
#   Extra flags for `restic backup`.
#
# @param forget_flags
#   Retention flags for `restic forget`, run after each successful backup.
#
class profile::core::libvirt_backup (
  Boolean $enable = false,
  Optional[Variant[Sensitive[String[1]], String[1]]] $id = undef,
  Optional[Variant[Sensitive[String[1]], String[1]]] $key = undef,
  Optional[Variant[Sensitive[String[1]], String[1]]] $password = undef,
  String[1] $host = 's3.backups-core.chango.ls.lsst.org',
  String[1] $bucket = "backups-core/${facts['networking']['fqdn']}",
  String[1] $backup_timer = 'Sun *-*-* 01:00:00',
  Array[Stdlib::Absolutepath, 1] $backup_path = [
    '/etc',
    '/root',
    '/var/lib/libvirt',
    '/var/lib/libvirt-backup',
    '/vm',
  ],
  Array[String[1]] $backup_flags = [],
  Array[String[1], 1] $forget_flags = ['--keep-last 4'],
) {
  unless $enable {
    return()
  }

  # fail rather than fall back to the global restic::* credentials
  [['id', $id], ['key', $key], ['password', $password]].each |$p| {
    if $p[1] =~ Undef {
      fail("profile::core::libvirt_backup::${p[0]} must be set when enable is true")
    }
  }

  # keep the secrets out of catalogs and reports, however hiera returns them
  $_id       = Sensitive($id.unwrap)
  $_key      = Sensitive($key.unwrap)
  $_password = Sensitive($password.unwrap)

  include restic

  $repo   = 'chango'
  $unit   = "restic_backup_${repo}.service"
  $script = '/usr/local/sbin/libvirt-backup'
  $restic = $restic::binary

  file { $script:
    ensure => file,
    owner  => 'root',
    group  => 'root',
    mode   => '0755',
    source => "puppet:///modules/${module_name}/core/libvirt_backup.sh",
  }

  file { '/var/lib/libvirt-backup':
    ensure => directory,
    owner  => 'root',
    group  => 'root',
    mode   => '0700',
  }

  restic::repository { $repo:
    type            => 's3',
    host            => $host,
    bucket          => $bucket,
    id              => $_id,
    key             => $_key,
    password        => $_password,
    backup_path     => $backup_path,
    backup_flags    => ['--exclude=*.restic-overlay'] + $backup_flags,
    backup_pre_cmd  => "${script} freeze",
    backup_post_cmd => [
      "${script} thaw",
      "${restic} forget \$GLOBAL_FLAGS --group-by host --prune ${forget_flags.join(' ')}",
    ],
    backup_timer    => $backup_timer,
    enable_backup   => true,
    enable_forget   => false,
    require         => File[$script, '/var/lib/libvirt-backup'],
  }

  # merge the overlays back even if the backup fails
  systemd::dropin_file { 'libvirt-backup-thaw.conf':
    unit    => $unit,
    content => @("CONF"),
      [Service]
      ExecStopPost=${script} thaw
      TimeoutStopSec=6h
      | CONF
  }
}
