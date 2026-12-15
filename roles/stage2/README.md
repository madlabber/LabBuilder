# stage2

Runs LabBuilder a second time **inside a lab**, on the lab's Ansible VM, where the lab's own vCenter and ESXi hosts are reachable directly. Used by the last play in `main.yml` ("Stage 2 inside the pod") for hosts in the `stage2` group.

From outside (stage 1, LabBuilder):
1. Runs on the lab runner (`lab_runner_hostname`), which "Configure the lab runner" (roles/configure_runner) has just set up: LabBuilder's key for root (`runner_ssh_key`) and a Python 3.12 venv (`runner_venv`). It stops with a message if the `stage2` host isn't the lab runner.
2. Finds the lab gateway's WAN address (`tasks/{{host_type}}/gateway_wan.yml`), which forwards `lab_runner_port` (default 22) to the runner's port 22.
3. Over SSH through the gateway: adds `stage2_pip_extra` and `stage2_collections_extra` to the venv, and copies LabBuilder to `/root/LabBuilder`, **without** `files/`, `vars/`, `inventories/` or `.git`. Then it copies `stage2_files` to the runner's `files/`, has the runner download `stage2_files_urls` into `files/` (files the outer runner doesn't have; skipped when already there), and fixes each OVA in `stage2_patch_ovas`.
4. Writes the inner lab's **blueprint** (`inventories/stage2.yml`, from `stage2_inventory_file` or the inline `stage2_inventory`), **vars file** (`vars/stage2.yml`, from `stage2_main_vars_file` or `stage2_main_vars`) and **credentials** (`vars/stage2-credentials.yml`, from `stage2_credentials`, by default only `default_lab_password`). The outer lab fills in every `{{ }}` first, so the inner blueprint can use the outer lab's values (`{{ lab_networks.lan.gateway }}`, `{{ hostvars['vc01'].ip_address }}`), and the lab password is written in plain text on the runner (the lab's users have it anyway). The outer `vars/` never enters the lab.
5. Runs the venv's `ansible-playbook main.yml -i inventories/stage2.yml -e mainvars=vars/stage2.yml -e secrets=vars/stage2-credentials.yml` on the VM, waits for it, and fails if it fails. The log stays on the VM: `/root/LabBuilder/stage2.log`.

The inner blueprint is an ordinary LabBuilder blueprint, so anything the outer lab can build, the inner lab can build. An OVA listed in `stage2_patch_ovas` is unpacked on the runner by `roles/deploy_ovf_generic/files/fix_ovf.py` to `files/<name>-ovf/<name>.ovf` (`<name>`: the OVA's file name without `.ova`), with each VirtualSystem's `<Info>`/`<Name>` moved to the front, where the OVF standard puts them, and the manifest updated. Nutanix Move 6.3's OVF has them after its sections; the vSphere Client accepts that, but vCenter's import API (and so `vmware_deploy_ovf`) refuses it with "Missing child element 'Info'". The inner blueprint then uses the fixed OVF (`ovf_file: files/Nutanix-Move-ovf/Nutanix-Move.ovf`).

Stage 2 is the last play in `main.yml`. By then the outer LabBuilder has set up the lab's vCenter with `roles/configure_vsphere` (datacenter, cluster, hosts, through the lab runner), and each ESXi host made its own datastores while it was built (`local_datastores` in `roles/build_from_iso_esx`).

```yaml
all:
  vars:
    lab_runner_hostname: "ansible"   # the runner; the gateway forwards WAN port 22 (lab_runner_port) to it
centos:                       # the Ansible VM (roles/build_from_iso_centos)
  hosts:
    ansible: { ip_address: 192.168.0.22, distro: alma, version: "9", install_ansible: true }
stage2:
  hosts:
    ansible:
  vars:
    stage2_inventory_file: "{{ playbook_dir }}/inventories/<lab>_stage2.yml"   # or stage2_inventory: (inline)
    stage2_main_vars:                                                          # or stage2_main_vars_file:
      vcenter_address: "{{ hostvars['vc01'].ip_address }}"
      vcenter_username: administrator@vsphere.local
      vcenter_password: "{{ lab_password }}"
      vcenter_datacenter: "Datacenter"
      vcenter_cluster: "Cluster"
      esxi_hostname: esx01
      esxi_username: root
      esxi_password: "{{ lab_password }}"
      vm_datastore: "datastore1"
      iso_datastore: "datastore1"
      vm_network: "VM Network"
    # stage2_credentials: { default_lab_password: "{{ lab_password }}" }   # the default
    stage2_files: [ "{{ playbook_dir }}/files/<file>", ... ]                # copied to the runner's files/
    stage2_files_urls: [ "https://<url>", ... ]                            # downloaded by the runner
    stage2_patch_ovas: [ Nutanix-Move.ova ]                                # OVFs vCenter's import refuses
```
The keys carry the `stage2_` prefix because `inventory_file` is an Ansible built-in variable and `credentials` is LabBuilder's credentials-file path. See `inventories/lab_nutanix_move.yml` (with `lab_nutanix_move_stage2.yml`) and `inventories/lab_hpevme.yml` (inline).
