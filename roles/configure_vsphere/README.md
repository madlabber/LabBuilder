# configure_vsphere

Sets up a lab's vCenter once everything is built: datacenters, clusters (with HA and DRS), their
ESXi hosts and NFS datastores. main.yml runs it at the end, for each host in the `vcenter` group that has a
`datacenters` list. Reruns leave what's already there alone.

## Inventory

```yaml
vcenter:
  hosts:
    vc01:
      ip_address: 192.168.0.50
      vm_fqdn: "vc01.{{lab_domain_name}}"
      datacenters:
      - name: "Datacenter"
        clusters:
        - name: "Cluster"
          ha_enabled: true
          drs_enabled: true
          drs_mode: "fullyAutomated"   # fullyAutomated, partiallyAutomated or manual
          hosts:
            - esx01                    # inventory name or FQDN; added by FQDN (name.lab_domain_name)
          nfs_datastores:              # optional: mounted on every host listed above
            - name: "ds01"
              server: 192.168.0.115    # the NFS LIF
              path: "/ds01"            # default: /<name>
              # type: nfs41            # default: nfs (NFS v3)
```

HA and DRS are only set on clusters that list `ha_enabled` / `drs_enabled`. vCenter's login is
`administrator@vsphere.local` (`vsphere_admin_user`) with `lab_password`, and the hosts' is root
with `lab_password`, as the vCenter and ESXi builds set them.

## How it reaches vCenter

- If vCenter's port 443 answers from the machine running LabBuilder, the tasks run there. When
  the lab has no runner this is the only way, so LabBuilder waits for a vCenter that is still
  starting, up to `configure_vsphere_wait` seconds (default 5400).
- If not (the lab network is isolated), they run on the lab runner: the Ansible VM named by
  `lab_runner_hostname`, set up by `roles/configure_runner` just before this role. LabBuilder
  reaches it at the gateway's WAN address, port 22 (`tasks/lab_runner.yml`, which finds that
  address the same way on each platform with `tasks/{{host_type}}/gateway_wan.yml`).
  A vCenter that was just built can take a long time to answer, so the runner waits for it,
  up to `configure_vsphere_wait` seconds (default 5400).
- If neither works, the host is skipped with a message.

Works the same when the lab is built on vCenter, a standalone ESXi host or Proxmox.
