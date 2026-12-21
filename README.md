# LabBuilder
A collection of playbooks and tooling for building labs

## About
This project uses ansible to build and configure virtual machines as defined in a lab blueprint.  The lab blueprint describes the lab environment's networking and virtual machine topology in ansible inventory yaml format.  Blueprints are stored in the inventories folder.

There are two ways to use this library:
1. Write a playbook that calls the roles and tasks to assemble a lab, 
2. Write an inventory file that describes a lab and pass it to the main.yml playbook.
    ```
    .venv/bin/ansible-playbook main.yml -i inventories/lab_mylabblueprint.yml
    ```
   or use the makefile task runner:
   ```
   make build lab_mylabbueprint
   ```
There are numerous example lab blueprints in the inventories folder.

# requirements
ansible 2.14+
ansible-galaxy collections: 
- See requirements.yml

python libraries:
- See pyproject.toml

Additional packages:
- see bindep.txt

Supported Hypervisors:
- vSphere 7.x, 8.x or 9.x
- Standalone ESXi 7.x, 8.x, or 9.x (esxi free license not supported)
- Proxmox 9.x

# Getting started
--------
## Using make 
1. Create the project virtual environment and install its dependencies:
    ``` 
    make install 
    ```
    This creates `.venv` and installs the project dependencies there. The sudo or "BECOME Password" prompt is only for Ansible's system configuration tasks.

    Python 3.11 to 3.13 is required (ansible-core is held at 2.19, which does not run on newer Python). If needed, `make install` installs Python 3.11 with Homebrew on macOS, or the system package manager on Debian/Ubuntu and RHEL-family Linux. Install [Homebrew](https://brew.sh) first on macOS.
    Makefile commands use the tools in `.venv` regardless of whether another Python environment is active.

2. Configure your virtualization hosting environment variables in the main vars file:
    ```
    make configure
    ```

3. Add the ISOs and OVAs for components you intend to deploy to the files folder on the ansible controller

4. Select or customize a lab blueprint from the inventories folder, i.e. lab_test.yml

5. Optionally, check that everything the blueprint needs is there: its ISOs, OVAs and other files, and on VMware the cluster, hosts, datastores and networks. It changes nothing, and lists any problems to fix before the build. Proxmox's storage and networks are not checked.
    ```
    make check lab_test
    ```

6. Prepare the environment to host the lab blueprint
    ```
    make prep lab_test
    ```

7. Build the lab blueprint
    ```
    make build lab_test
    ```
8. Optionally, assemble the VMs into a vApp (vCenter with DRS environments only)
    ```
    make post lab_test
    ```
    `make build lab_test state=absent` removes the vApp again, with the DRS rules and groups `make post` made. A vApp that still has something in it stays.
    
### Using an alternate config
You can use alternate config files to target different hosting environments.  For example you may have one environment hosted on VMware, and another environment hosted on Proxmox.

1. create an alternate config file
   ```
   make configure config=altconfig
   ```
2. use the alternate config in the make commands
   ```
   make prep lab_test config=altconfig
   make build lab_test config=altconfig

### Building a portion of a blueprint
You may want to limit the build to only a portion of a blueprint, as shown in these examples:
```
make lab_test limit=win1
make lab_test config=altconfig limit=gateway,dc01,ansible
```

### Overriding the datastore in the blueprint
You may want to build the VMs in a datastore other than the one specified in the blueprint:
```
make build lab_test datastore=datastore1
```

Note: To persistenly override the blueprint's per-lab datastores, set the lab_vm_datastore override in your mainvars. 

### Lab networks in a blueprint
A blueprint can describe its networks in one `lab_networks` map instead of the flat `lab_lanN_*` variables:
```
lab_networks:
  wan:
    portgroup: "{{ vm_network }}"
  lan:                                # the lab LAN, unless lab_network names another
    label:     "Mgmt Network"         # optional, for the diagram
    vlan:      4095                   # optional; without it prep picks a free VLAN
    portgroup: "{{ lab_name }}_net1"  # required
    cidr:      "192.168.0.0/24"       # optional
    gateway:   "192.168.0.1"          # optional
    dns:       [192.168.0.11]         # optional, a list
  cluster_network:                    # any name
    portgroup: "{{ lab_name }}_net2"
```
The hosts connect to the network named by `lab_network` (default `lan`). A host with one NIC plugs into it, and can set its own. A host with more NICs lists its ports as before, naming each network directly, e.g. `eth1: "{{ lab_networks.cluster_network.portgroup }}"`. `make prep` makes a port group for each network but `wan`, in the order they're written. When no switch has a port group named by `vm_network` (most blueprints' `wan`), `make prep` makes it on `esxi_vswitch` with that network's `vlan`, or without a VLAN, like the "VM Network" ESXi makes when it is installed; teardown leaves it, since every lab uses it. The playbooks read `lab_networks`: each play in `main.yml` maps a host's network to its roles' variables. A blueprint with the flat `lab_lanN_*` variables gets `lab_networks` built from them (`tasks/lab_networks.yml`: `lab_wan_portgroup` is `wan`, `lab_lan1` is `lan`, `lab_lan2` to `lab_lan8` are `lan2` to `lan8`), and works as before. See `inventories/lab_test.yml`.

### Distributed switches
With vCenter, a lab's networks can go on a distributed switch (VDS) instead of a standard vSwitch, so the lab builds and runs on any host in the cluster. Set it in `vars/main.yml`:
```
vswitch_type: "distributed"     # standard (default) or distributed
esxi_vswitch: "DSwitch1"        # the switch, in both cases
```
Every host in the cluster must be on that switch, it must be version 6.6 or later, and the VLANs in the pool (`vlan_start`, `vlan_count`) must be free and reach every host.

- `make prep` makes a port group for each lab network on `esxi_vswitch`, with a free VLAN from the pool. A blueprint with its own `lab_vswitch`, or a `vlan` on any of its networks (in-guest VLAN tagging), gets a distributed switch of its own without physical NICs, so its VLANs can't meet the real ones. That switch has one host until `make post`, because the lab's VMs only reach each other on the same host.
- `make post` keeps the lab on one host, and lets it move when that host fails or goes into maintenance.
- `make lab <blueprint> state=absent` removes the lab's networks after its VMs. It only removes what LabBuilder made for that lab, and never the WAN network or `esxi_vswitch` itself.

A lab that already has standard port groups keeps them: remove them before `make prep` to move it to the distributed switch.

### Printing the inventory graph of a blueprint
You may print a list of VMs included in a blueprint using make graph:
```
make graph lab_test
```

## Using ansible-playbook
1. Create the project environment and install its dependencies:
    ``` 
    python3 -m venv .venv
    .venv/bin/python -m pip install -e .
    .venv/bin/ansible-playbook playbooks/install.yml -K
    ```
2. Configure your virtualization hosting environment variables in the main vars file:
    ```
    vars/main.yml
    ```
3. Add the ISOs and OVAs for components you intend to deploy to the files folder on the ansible controller

4. Select or customize a lab blueprint from the inventories folder

5. Run the prep.yml playbook to provision any required networking and storage defined in the blueprint
    ```
    .venv/bin/ansible-playbook playbooks/prep.yml -i inventories/lab_template.yml
    ```
6. Run the main.yml playbook to build the lab environment as defined in the blueprint
    ```
    .venv/bin/ansible-playbook main.yml -i inventories/lab_template.yml
    ```

### using alternate main vars with ansible-playbook
The default vars related to the lab hosting infrastructure are read from vars/main.yml
To load an alternate configuration, store an alternate set of vars in vars/\<altconfig\>.yml and load it at runtime with:
    
     - -e mainvars=\<altconfig\>.yml

To make this persistent, update this entry in defaults/main.yml:
    
    mainvars: vars/main.yml


# Adding ISO and OVA files
The various VM build roles require installation media or OVA files.  In some cases these can be downloaded on demand, in other cases they need to be added to the files folder. 

ISO files can be prepopulated by copying them into the ISO datastore.  
Vendor OVA files need to be staged in the LabBuilder "files" folder. 

## Installation Sources that will be downloaded as needed:
 - pfsense install ISOs
 - Windows Install ISOs
 - Most linux install ISOs 

## Installation Sources that need to be added manually:
 - RedHat linux ISOs
 - VMware ESXi ISO files
 - Nested ESXi OVA files
 - vCenter OVA files
 - NetApp Simulator OVA files
 - NetApp ONTAP Select eval OVA files
 - NetApp StorageGrid OVA files
 - NetApp AIQUM installer files

## PVE Notes
Most components can now build on PVE hosts, with the following general exceptions:
  - Interconnected Serial ports are not configured on PVE hosts
  - Shared virtual disks are not built on PVE hosts

## Proxmox Compatibility Status
| Component   | VMware | Proxmox | Notes 
|-------------|--------|---------|-------
| centos      | YES    | YES     | Includes RHEL,Rocky,Alma,Stream
| windows     | YES    | YES     | 
| Ubuntu      | YES    | YES     | 
| pfsense     | YES    | YES     | 
| ESX         | YES    | YES     | 
| Proxmox     | YES    | YES     | 
| XCP-NG      | YES*   | NO      | *experimental: only 8.2.1 on vmware*
| AIQUM       | YES    | YES     | Use install_file: (aiqum installer .zip)
| OTS Eval    | YES    | YES     | 
| SGWS        | YES    | NO*     | 12.0; grid install and S3 endpoint by configure_storagegrid. PVE: Install StorageGrid on Linux
| VCENTER     | YES    | YES     | 
| VSIM        | YES    | YES*    | PVE: HA pairs are rendered as non-ha nodes
| OVF         | YES    | YES*    | Generic OVF deployment on Proxmox is best effort.
| Nested ESXi | YES    | NO*     | Deprecated: use ESX (iso) instead

## License

This project is licensed under the [MIT License](LICENSE).