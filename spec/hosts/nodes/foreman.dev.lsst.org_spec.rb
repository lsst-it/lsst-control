# frozen_string_literal: true

require 'spec_helper'

describe 'foreman.dev.lsst.org', :sitepp do
  on_supported_os.each do |os, os_facts|
    next unless os =~ %r{almalinux-9-x86_64}

    context "on #{os}" do
      let(:facts) do
        lsst_override_facts(os_facts,
                            is_virtual: true,
                            virtual: 'kvm',
                            dmi: {
                              'product' => {
                                'name' => 'KVM',
                              },
                            })
      end
      let(:node_params) do
        {
          role: 'foreman',
          site: 'dev',
        }
      end
      let(:ntpservers) do
        %w[
          ntp.shoa.cl
          ntp.cp.lsst.org
          1.cl.pool.ntp.org
          1.south-america.pool.ntp.org
        ]
      end
      let(:nameservers) do
        %w[
          139.229.134.53
          139.229.134.54
          139.229.134.55
        ]
      end
      let(:dhcp_interfaces) do
        %w[
          enp1s0
        ]
      end

      include_context 'with nm interface'

      it { is_expected.to compile.with_all_deps }

      it_behaves_like 'vm'
      it_behaves_like 'dhcp server'

      context 'with enp1s0' do
        let(:interface) { 'enp1s0' }

        it_behaves_like 'nm enabled interface'
        it_behaves_like 'nm ethernet interface'
        it { expect(nm_keyfile['ipv4']['address1']).to eq('139.229.134.5/24,139.229.134.254') }
        it { expect(nm_keyfile['ipv4']['dns']).to eq('139.229.134.53;139.229.134.54;139.229.134.55;') }
        it { expect(nm_keyfile['ipv4']['dns-search']).to eq('dev.lsst.org;') }
        it { expect(nm_keyfile['ipv4']['method']).to eq('manual') }
      end

      it do
        is_expected.to contain_dhcp__pool('IT-Dev').with(
          network: '139.229.134.0',
          mask: '255.255.255.0',
          range: ['139.229.134.120 139.229.134.179'],
          gateway: '139.229.134.254',
        )
      end

      it do
        is_expected.to contain_dhcp__pool('BDC-Ayekan').with(
          network: '139.229.144.0',
          mask: '255.255.255.192',
          range: ['139.229.144.40 139.229.144.59'],
          gateway: '139.229.144.62',
        )
      end

      it do
        is_expected.to contain_dhcp__pool('DEV-MGT').with(
          network: '139.229.144.64',
          mask: '255.255.255.192',
          range: ['139.229.144.100 139.229.144.123'],
          gateway: '139.229.144.126',
        )
      end

      it do
        is_expected.to contain_dhcp__pool('REUNA').with(
          network: '146.83.158.0',
          mask: '255.255.255.128',
          range: ['146.83.158.10 146.83.158.20'],
          gateway: '146.83.158.1',
          static_routes: [
            { 'network' => '34.0.48', 'mask' => '20', 'gateway' => '146.83.158.1' },
            { 'network' => '34.2', 'mask' => '16', 'gateway' => '146.83.158.1' },
            { 'network' => '34.4.16', 'mask' => '20', 'gateway' => '146.83.158.1' },
            { 'network' => '34.4.128', 'mask' => '17', 'gateway' => '146.83.158.1' },
            { 'network' => '34.20.128', 'mask' => '17', 'gateway' => '146.83.158.1' },
            { 'network' => '34.63', 'mask' => '16', 'gateway' => '146.83.158.1' },
            { 'network' => '34.92', 'mask' => '14', 'gateway' => '146.83.158.1' },
            { 'network' => '34.100', 'mask' => '14', 'gateway' => '146.83.158.1' },
            { 'network' => '34.104', 'mask' => '14', 'gateway' => '146.83.158.1' },
            { 'network' => '34.108', 'mask' => '14', 'gateway' => '146.83.158.1' },
            { 'network' => '34.118.248', 'mask' => '23', 'gateway' => '146.83.158.1' },
            { 'network' => '34.124', 'mask' => '14', 'gateway' => '146.83.158.1' },
            { 'network' => '34.176', 'mask' => '16', 'gateway' => '146.83.158.1' },
            { 'network' => '34.183', 'mask' => '16', 'gateway' => '146.83.158.1' },
            { 'network' => '34.184', 'mask' => '16', 'gateway' => '146.83.158.1' },
            { 'network' => '34.186.128', 'mask' => '18', 'gateway' => '146.83.158.1' },
            { 'network' => '35.212', 'mask' => '14', 'gateway' => '146.83.158.1' },
            { 'network' => '35.220', 'mask' => '14', 'gateway' => '146.83.158.1' },
            { 'network' => '35.235.64', 'mask' => '18', 'gateway' => '146.83.158.1' },
            { 'network' => '35.236.0', 'mask' => '17', 'gateway' => '146.83.158.1' },
            { 'network' => '35.240', 'mask' => '14', 'gateway' => '146.83.158.1' },
            { 'network' => '35.243.0', 'mask' => '21', 'gateway' => '146.83.158.1' },
          ],
        )
      end
    end # on os
  end # on_supported_os
end # role
