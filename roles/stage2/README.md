# stage2

Runs LabBuilder a second time **inside a lab**, on the lab's Ansible VM, where the lab's own vCenter and ESXi hosts are reachable directly. Used by the last play in `main.yml` ("Stage 2 inside the pod") for hosts in the `stage2` group.

From outside (stage 1, LabBuilder):
1. Runs on the lab runner (`lab_runner_hostname`), which "Configure the lab runner" (roles/configure_runner) has just set up: LabBuilder's key for root (`runner_ssh_key`) and a Python 3.12 venv (`runner_venv`). It stops with a message if the `stage2` host isn't the lab runner.
2. Finds the lab gateway's WAN address (`tasks/{{host_type}}/gateway_wan.yml`), which forwards `lab_runner_port` (default 22) to the runner's port 22.
3. Over SSH through the gateway: adds `stage2_pip_extra` and `stage2_collections_extra` to the venv, and copies LabBuilder to `/root/LabBuilder`, **without** `files/`, `vars/`, `inventories/` or `.git`. Then it copies only the binaries stage 2 needs (`stage2_isos`, `stage2_files`, `stage2_ovas`).
4. Generates the stage 2 **blueprint** (`inventories/stage2.yml`) and **vars file** (`vars/stage2.yml`, `vars/stage2-credentials.yml`) for the lab's own vCenter. They hold only the lab password; the outer `vars/` never enters the lab.
5. Runs the venv's `ansible-playbook main.yml -i inventories/stage2.yml -e mainvars=vars/stage2.yml -e credentials=vars/stage2-credentials.yml` on the VM, waits for it, and fails if it fails. The log stays on the VM: `/root/LabBuilder/stage2.log`.

An OVA can be marked `fix_ovf: true`: `files/fix_ovf.py` unpacks it on the runner and moves each VirtualSystem's `<Info>`/`<Name>` to the front, where the OVF standard puts them, and updates the manifest. Nutanix Move 6.3's OVF has them after its sections; the vSphere Client accepts that, but vCenter's import API (and so `vmware_deploy_ovf`) refuses it with "Missing child element 'Info'".

Stage 2 is the last play in `main.yml`. By then the outer LabBuilder has set up the lab's vCenter with `roles/configure_vsphere` (datacenter, cluster, hosts, through the lab runner), and each ESXi host made its own datastores while it was built (`local_datastores` in `roles/build_from_iso_esx`). The generated blueprint uses the `ovf` play ("Deploy OVF files") and any `stage2_groups`. `stage2_isos` and `stage2_files` are copied to the runner's `files/`.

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
    stage2_vcenter: vc01          # inventory name of the lab's vCenter
    stage2_esx_hosts: [esx01]
    stage2_isos: [ <file in files/>, ... ]       # copied to the runner's files/
    stage2_ovas: [ { name: move, ova: Nutanix-Move.ova, fix_ovf: true } ]   # optional: networks, properties
```
See `inventories/lab_nutanix_move.yml`.
