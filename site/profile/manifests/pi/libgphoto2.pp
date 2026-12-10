# @summary
#  This class installs the libgphoto2 package

class profile::pi::libgphoto2 {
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
    ensure => 'installed',
  }

  file { '/usr/lib64/libgphoto2.so.6.4.0':
    ensure => 'file',
    mode   => '0755',
  }
}
