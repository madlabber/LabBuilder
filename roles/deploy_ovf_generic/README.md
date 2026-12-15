# deploy_ovf_generic

Deploys an OVA or OVF on **vCenter**, a **standalone ESXi host** or **Proxmox**, with the parameters of `community.vmware.vmware_deploy_ovf`. It is for appliances that have no role of their own; an appliance with a dedicated role that works (vsim, ONTAP Select, vCenter, AIQUM) keeps using that role.

The platform comes from the vars file, as in the other roles: `pve_address` set means Proxmox; otherwise `vcenter_address`, and with no vCenter the ESXi host (`esxi_address`, `esxi_username`, `esxi_password`, datacenter `ha-datacenter`).

## Parameters

| Variable | Default | |
|---|---|---|
| `ovf` | | The OVA or OVF, relative to LabBuilder (`files/Nutanix-Move.ova`) or absolute |
| `vm_name` | | The VM's name (on Proxmox, `_` becomes `-`) |
| `datastore` | | VMware datastore, or Proxmox storage (mapped through `pve_datastores`) |
| `networks` | `{}` | OVF network name &rarr; lab network, e.g. `{ "VM Network": "{{ lab_networks.lan.portgroup }}" }`. An OVF network not listed keeps its own name. |
| `properties` | `{}` | OVF property key &rarr; value. On Proxmox the short key (`hostname` for `guestinfo.hostname`) works too. |
| `deployment_option` | `""` | e.g. `small`; empty means the OVF's default. An unknown option fails with the valid ones. |
| `power_on` | `true` | |
| `wait_for_ip_address` | `false` | On Proxmox this needs the QEMU guest agent in the appliance |
| `state` | `present` | `present` leaves an existing VM alone; `absent` removes it; `force` removes it and deploys again |
| **VMware only** | | |
| `disk_provisioning` | `thin` | |
| `inject_ovf_env`, `enable_hidden_properties` | `true`, `false` | Passed to `vmware_deploy_ovf` |
| `cluster`, `folder` | `vcenter_cluster`, `""` | vCenter only |
| `fix_ovf` | `true` | Fix an OVF vCenter's import refuses before deploying it (below) |
| **Proxmox only** | | |
| `pve_ovf_dir` | `import_path` | Where on the host the OVA is copied and unpacked |
| `pve_keep_ova` | `true` | Keep the OVA's copy there for the next deploy |
| `pve_cpu` | `host` | CPU type (`host` passes virtualization through, for nested hypervisors) |
| `pve_fix_guest` | `false` | For a Linux appliance built for VMware: name its NICs as VMware does and give it its properties through `vmtoolsd` (below) |

In a blueprint, the `ovf` group's hosts use this role through the "Deploy OVF files" play in `main.yml`: `ovf_file`, `ovf_networks`, `ovf_properties` and `ovf_deployment_option` become `ovf`, `networks`, `properties` and `deployment_option`, and the VM is named `lab_prefix` + the host's name. The other parameters can be set on the host (`pve_fix_guest: true`).

## Example

```yaml
- name: Deploy Nutanix Move
  ansible.builtin.include_role:
    name: deploy_ovf_generic
  vars:
    ovf: files/Nutanix-Move.ova
    vm_name: "{{ lab_prefix }}move"
    datastore: "{{ lab_vm_datastore }}"
    networks: { "VM Network": "{{ lab_networks.lan.portgroup }}" }
    properties: {}
    wait_for_ip_address: true
```

## How it works

`files/ovf_info.py` reads the OVF (from inside the OVA, without unpacking it) into JSON: CPUs and cores, memory, firmware, each disk with its controller, slot, file and capacity, CD-ROMs, NICs, the deployment options, and the properties. It keeps only the hardware of the chosen deployment option, and works out disk sizes set by a property (ONTAP Select's `${Data-disk}`). Compressed or split disks and multi-VM OVFs (VirtualSystemCollection) are not supported yet and fail with a message.

**VMware.** `vmware_deploy_ovf` with the parameters above. If `fix_ovf` is on and the OVF puts a VirtualSystem's `<Info>`/`<Name>` after its sections (Nutanix Move 6.3), `files/fix_ovf.py` first unpacks the OVA to `files/<vm_name>-ovf/` with those moved to the front and the manifest updated, because vCenter's import refuses it ("Missing child element 'Info'"); the folder is removed afterwards. stage2 uses the same script for `stage2_patch_ovas`.

A standalone ESXi host keeps no vApp options, so an appliance gets only the properties passed to it, through the `guestinfo.ovfEnv` that `inject_ovf_env` writes, and only if the VM is powered on in the same call. On a standalone host the role therefore fills in every OVF property's default (for the chosen deployment option) under the given values, as vCenter would: nested ESXi, for example, applies its settings only when it gets all of its keys.

**Proxmox.** Proxmox can't import an OVF with its hardware, so the role builds the VM from what the OVF says:
1. Copies the OVA to `pve_ovf_dir` (sftp, temp files on that storage) and unpacks only its disks.
2. `qm create` with the OVF's CPUs, memory, firmware (UEFI gets an EFI disk without pre-enrolled keys), the SCSI controller (LSI Logic, LSI SAS and BusLogic become `lsi`, PVSCSI `pvscsi`) and the NICs (vmxnet3, e1000e, e1000; each on the bridge and VLAN of its lab network in `pve_networks`).
3. Imports each disk with `import-from` on its original controller and slot, so a vsim's four IDE disks stay `ide0`-`ide3`. A disk the OVF defines with no file (vCenter's data disks) is created empty at its capacity. The VM boots from the first disk.
4. If the OVF has properties, writes `ovf-env.xml` (the OVF standard's environment: the given values, else the deployment option's value, else the defaults) to an ISO labelled `OVF_ENV` and attaches it as a CD-ROM on a free IDE slot, else SATA. An appliance gets its settings this way only if it looks for that CD; most appliances read them from VMware's guestInfo channel, which Proxmox doesn't have.
5. With `pve_fix_guest`, prepares a Linux appliance's root file system before its first boot (`templates/guest_fix.sh.j2`, run on the Proxmox host; the same nbd approach as `deploy_ovf_vcenter`'s Proxmox path, but generic). It finds the root file system on the first disk (a partition or an LVM volume with `/etc/os-release`) and writes:
   - a systemd `.link` file per NIC whose OVF item pins a PCI slot (`slotInfo.pciSlotNumber`), naming it `ens<slot>` as VMware does. Appliances often configure a fixed name: NetApp Console expects `ens192` and otherwise reports no link.
   - the OVF environment as `/etc/labbuilder/ovf-env.xml` (mode 0600; it can hold passwords) and a wrapper in place of `vmtoolsd` and `vmware-rpctool` that answers `info-get guestinfo.ovfEnv` (and `info-set`) from it, passing every other call to the real tool (`<tool>.labbuilder-real`). Appliances that read their settings this way, as most VMware appliances do, then get their properties on Proxmox.
   - a wrapper in place of `vmware-toolbox-cmd` that lets `timesync enable`/`disable`/`status` succeed and passes everything else on. The real tool refuses to run outside VMware, and some appliances stop their first boot when turning off VMware Tools time sync fails (NetApp Console); on Proxmox, QEMU keeps the time.

   With no Linux root file system on the first disk (ESXi, ONTAP) it changes nothing.
6. Starts the VM, optionally waits for an IPv4 address from the guest agent, and removes the unpacked disks.

Tested on Proxmox 9.2: vsim 9.16.1 (boots to the loader), Nutanix Move (boots), nested ESXi 8.0u3 (boots; EFI, PVSCSI), ONTAP Select Deploy 9.19.1 with `pve_fix_guest` (takes its host name and static IP from the properties; web UI up), vCenter 8.0.3 tiny (17 disks, 15 of them created empty; deploy only). On vCenter 8.0.3 and on a standalone ESXi host (8.0.3): vsim, Nutanix Move through `fix_ovf`, nested ESXi 8.0u3 and ONTAP Select Deploy (static IPs from their properties), ONTAP Select 9.19.1 small (builds its cluster from its properties) and NetApp Console 5.1.0 (web UI up). On Proxmox, ONTAP Select gets the right hardware for its deployment option but doesn't boot this way: it needs virtio and boot arguments, which `deploy_ovf_ontapselecteval` provides.
