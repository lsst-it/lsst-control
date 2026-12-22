# frozen_string_literal: true

require 'spec_helper'

describe 'profile::core::libvirt_backup' do
  on_supported_os.each do |os, os_facts|
    context "on #{os}" do
      let(:facts) { os_facts }

      context 'with no parameters' do
        it { is_expected.to compile.with_all_deps }
        it { is_expected.not_to contain_class('restic') }
        it { is_expected.not_to contain_file('/usr/local/sbin/libvirt-backup') }
        it { is_expected.not_to contain_restic__repository('chango') }
      end

      context 'with enable and credentials' do
        let(:params) do
          {
            enable: true,
            id: sensitive('id'),
            key: sensitive('key'),
            password: sensitive('password'),
          }
        end

        it { is_expected.to compile.with_all_deps }

        it do
          is_expected.to contain_file('/usr/local/sbin/libvirt-backup').with(
            ensure: 'file',
            mode: '0755',
            source: 'puppet:///modules/profile/core/libvirt_backup.sh',
          )
        end

        it do
          is_expected.to contain_file('/var/lib/libvirt-backup').with(
            ensure: 'directory',
            mode: '0700',
          )
        end

        it do
          is_expected.to contain_restic__repository('chango').with(
            type: 's3',
            host: 's3.backups-core.chango.ls.lsst.org',
            bucket: "backups-core/#{facts[:networking]['fqdn']}",
            backup_path: %w[
              /etc
              /root
              /var/lib/libvirt
              /var/lib/libvirt-backup
              /vm
            ],
            backup_flags: ['--exclude=*.restic-overlay'],
            backup_pre_cmd: '/usr/local/sbin/libvirt-backup freeze',
            backup_post_cmd: [
              '/usr/local/sbin/libvirt-backup thaw',
              '/usr/bin/restic forget $GLOBAL_FLAGS --group-by host --prune --keep-last 4',
            ],
            backup_timer: 'Sun *-*-* 01:00:00',
            enable_backup: true,
            enable_forget: false,
          )
        end

        it do
          is_expected.to contain_systemd__dropin_file('libvirt-backup-thaw.conf').with(
            unit: 'restic_backup_chango.service',
            content: %r{^ExecStopPost=/usr/local/sbin/libvirt-backup thaw$},
          )
        end

        it { is_expected.to contain_systemd__unit_file('restic_backup_chango.service') }
        it { is_expected.to contain_systemd__timer('restic_backup_chango.timer') }
        it { is_expected.to contain_systemd__timer('restic_forget_chango.timer').with_ensure('absent') }

        context 'with plain string credentials' do
          let(:params) do
            super().merge(id: 'id', key: 'key', password: 'password')
          end

          it do
            is_expected.to contain_restic__repository('chango').with(
              id: sensitive('id'),
              key: sensitive('key'),
              password: sensitive('password'),
            )
          end
        end

        context 'with tuned schedule and retention' do
          let(:params) do
            super().merge(
              backup_timer: 'Sat *-*-* 03:00:00',
              forget_flags: ['--keep-weekly 8', '--keep-monthly 6'],
            )
          end

          it do
            is_expected.to contain_restic__repository('chango').with(
              backup_timer: 'Sat *-*-* 03:00:00',
              backup_post_cmd: [
                '/usr/local/sbin/libvirt-backup thaw',
                '/usr/bin/restic forget $GLOBAL_FLAGS --group-by host --prune --keep-weekly 8 --keep-monthly 6',
              ],
            )
          end
        end
      end
    end
  end
end
