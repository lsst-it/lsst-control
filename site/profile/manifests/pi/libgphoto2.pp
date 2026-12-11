# @summary
#  This class installs the libgphoto2 package
#
# @param version
# libgphoto2 package version, or 'installed'

class profile::pi::libgphoto2 (
  String $version = 'installed'
) {
  yumrepo { 'libgphoto2':
    descr               => 'Copr repo for libgphoto2 owned by mareuter',
    baseurl             => 'https://download.copr.fedorainfracloud.org/results/mareuter/libgphoto2/rhel-9-$basearch/',
    skip_if_unavailable => 'true',
    gpgcheck            => '1',
    gpgkey              => 'https://download.copr.fedorainfracloud.org/results/mareuter/libgphoto2/pubkey.gpg',
    enabled             => '1',
    target              => '/etc/yum.repo.d/libgphoto2.repo',
  }
  -> package { 'libgphoto2':
    ensure => $version,
  }

  file { '/usr/lib64/libgphoto2.so.6.4.0':
    ensure => 'file',
    mode   => '0755',
  }
}
