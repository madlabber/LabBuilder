# configure_runner

Sets up the lab runner: the Ansible VM inside the lab named by `lab_runner_hostname`. The gateway
forwards port 22 on its WAN address to it, and the `configure_*` roles that come after it in main.yml
(configure_vsphere so far) run their tasks there when the lab network isn't routed.

main.yml runs it after everything is built, on the host named by `lab_runner_hostname` (any group).
Reruns check the setup and change only what's missing, so it also works on runners built before.

What it does:
- Makes LabBuilder's SSH key (`runner_ssh_key`) if needed and adds it to the runner's root account
  through the platform (VMware guest operations, or `qm guest exec` on Proxmox), since root only
  takes a key over SSH.
- Over SSH through the gateway: installs `runner_dnf_packages`, makes the venv `runner_venv` with
  `runner_python`, and installs `runner_pip_packages` and `runner_collections` into it.

## Blueprint

```yaml
all:
  vars:
    lab_runner_hostname: "ansible"     # the runner
    lab_runner_port: 22                # optional: the gateway's WAN port forwarded to the runner's SSH (default 22)
  children:
    centos:
      hosts:
        ansible:
          ip_address: 192.168.0.14
          distro: "alma"
          version: "9"
          install_ansible: true
          # optional, defaults in defaults/main.yml:
          runner_pip_packages: ["ansible-core>=2.17,<2.21", pyvmomi, requests, netapp-lib]
          runner_collections: [vmware.vmware, "community.vmware:>=6.4.0,<7.0.0", netapp.ontap]
```

The gateway's `ssh_jumphost` defaults to the runner's `ip_address`; set it only to forward port 22
somewhere else. The runner setup uses dnf, so the runner is an Alma, Rocky or RHEL VM for now.

The runner itself is reached by pointing its own host at the gateway. Other roles reach it with
`tasks/lab_runner.yml`, which adds it to the inventory as `lab_runner` (the gateway's WAN address,
port 22, the venv's Python).
