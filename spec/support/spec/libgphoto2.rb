# frozen_string_literal: true

shared_examples 'libgphoto2' do
  it { is_expected.to contain_yumrepo('libgphoto2') }
  it { is_expected.to contain_package('libgphoto2').that_requires('Yumrepo[libgphoto2]') }
  it { is_expected.to contain_file('/usr/lib64/libgphoto2.so.6.4.0') }
end
