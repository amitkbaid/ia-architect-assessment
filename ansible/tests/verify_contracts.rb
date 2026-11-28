# frozen_string_literal: true

require 'yaml'

repo = File.expand_path('../..', __dir__)
terraform_main = File.read(File.join(repo, 'terraform/modules/postgresql-stateful-mig/main.tf'))
terraform_outputs = File.read(File.join(repo, 'terraform/modules/postgresql-stateful-mig/outputs.tf'))
network_example = File.read(File.join(repo, 'examples/terraform/networking/shared-vpc/terraform.tfvars.example'))

expected_device_name = 'postgres-data'
expected_by_id = '/dev/disk/by-id/google-postgres-data'

abort 'Terraform does not define the shared postgres-data device name' unless
  terraform_main.match?(/data_device_name\s*=\s*"#{Regexp.escape(expected_device_name)}"/)
abort 'Terraform template and stateful MIG do not share the device-name local' unless
  terraform_main.scan(/device_name\s*=\s*local\.data_device_name/).length >= 2
abort 'Terraform MIG interface does not publish the by-id device path' unless
  terraform_outputs.match?(%r{data_device_path\s*=\s*"/dev/disk/by-id/google-\$\{local\.data_device_name\}"})

ansible_device_files = %w[
  ansible/roles/postgresql_data_disk/defaults/main.yml
  ansible/inventories/group_vars/all.yml
  ansible/inventories/synthetic/hosts.yml
]
ansible_device_files.each do |relative|
  content = File.read(File.join(repo, relative))
  abort "#{relative} does not use #{expected_by_id}" unless content.include?(expected_by_id)
end

inventory = YAML.load_file(File.join(repo, 'ansible/inventories/synthetic/hosts.yml'))
vars = inventory.fetch('all').fetch('vars')
replication = vars.fetch('postgresql_replication_cidrs')
clients = vars.fetch('postgresql_client_cidrs')

abort 'Synthetic replication CIDR must match the production primary subnet example' unless
  replication == ['10.10.64.0/20'] && network_example.include?('ip_cidr_range = "10.10.64.0/20"')
abort 'Synthetic client CIDR must match the production GKE pod range example' unless
  clients == ['10.24.0.0/16'] && network_example.include?('pods_ip_cidr_range = "10.24.0.0/16"')
abort 'Replication and client CIDRs must remain distinct' unless (replication & clients).empty?

failover_playbook = File.read(File.join(repo, 'ansible/playbooks/manual-failover.yml'))
failover_runbook = File.read(File.join(repo, 'ansible/runbooks/shared-runner.md'))
abort 'Failover confirmation is not bound to the exact target managed instance' unless
  failover_playbook.include?("'PROMOTE:' ~ postgresql_db_cluster ~ ':' ~ failover_target_node_id")
abort 'DNS endpoint confirmation does not preserve the target-bound failover token' unless
  failover_playbook.include?('PROMOTE:{{ postgresql_db_cluster }}:{{ failover_target_node_id }}')
abort 'Shared runner example does not use the target-bound failover token' unless
  failover_runbook.include?('PROMOTE:prod-main:prod-main-db-p9k2')

puts 'Terraform/Ansible PostgreSQL device and CIDR contracts: PASS'
