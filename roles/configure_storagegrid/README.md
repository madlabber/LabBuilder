# configure_storagegrid

Installs a StorageGRID grid from nodes that deploy_ovf_storagegrid deployed, then adds an S3
endpoint. No web installer and no manual steps.

main.yml runs it in the "Configure StorageGRID" play, once per grid, for the primary admin node
(`node_type: VM_Admin_Node`, `admin_role` Primary). It reaches the admin node from the build box
when it can, otherwise through the lab runner (`tasks/lab_runner.yml`, see configure_runner).

What it does:
- Writes the grid's JSON from the `storagegrid` group and runs NetApp's `configure-storagegrid.py`
  from the archive. That covers the eval license, one site, NTP and DNS, the lab password for
  management and provisioning, node approval, and provisioning. It follows the install to 100%.
  - Nodes are named by their inventory names and keyed by `ip_address`.
  - The admin and gateway nodes are the primary NTP nodes.
  - The JSON is deleted afterwards because it holds passwords.
  - The recovery package and the script's log stay in `sg_workdir` (`/root/storagegrid`).
  - A marker file there (`<grid>.installed`) makes a rerun skip the install.
- Through the Grid Manager API (as root, no_log), adds the load-balancer endpoint
  `sg_s3_endpoint_name` on `sg_s3_endpoint_port`.
  - It's pinned to the gateway nodes (`apiGatewayNode`), or to the admin node if there are none.
  - It gets its own self-signed certificate for those nodes' names and IPs. In 12.0, an endpoint on
    the grid's global S3 certificate gets none, and its TLS handshake fails.
  - The role then waits for an S3 answer. The endpoint is found by name, so reruns leave it alone.
- Adds the S3 tenant accounts in `sg_tenants`, if the blueprint has any, and their buckets.
  - Each tenant's root user gets the lab password (Tenant Manager: `https://<admin node>/?accountId=<id>`).
  - Each tenant's root user gets one S3 access key, saved on the runner as an AWS credentials file,
    `sg_workdir/<grid>-<tenant>.s3` (mode 0600). Delete it to get a new key on the next run; the old
    key stays valid until it is removed in the Tenant Manager.
  - Accounts and buckets are found by name, so reruns only add what's missing. Nothing is removed.

## Blueprint

```yaml
storagegrid:
  vars:
    admin_ip: 192.168.0.170          # the primary admin node, for every node's OVF
    vm_num_cpus: 4                   # optional: deploy_ovf_storagegrid defaults to 8 and 24 GB
    vm_memory_mb: 16384
    sg_tenants:                      # optional
      - name: lab
        buckets: [lab-bucket]        # bucket names are unique across the grid
        quota_gb: 100                # optional; none = unlimited
  hosts:
    sgws-admin:    {ip_address: 192.168.0.170, node_type: VM_Admin_Node}
    sgws-storage1: {ip_address: 192.168.0.171, node_type: VM_Storage_Node}
    sgws-storage2: {ip_address: 192.168.0.172, node_type: VM_Storage_Node}
    sgws-storage3: {ip_address: 192.168.0.173, node_type: VM_Storage_Node}
    sgws-gateway:  {ip_address: 192.168.0.174, node_type: VM_API_Gateway}
```

A grid needs at least 3 storage nodes. `inventories/lab_test_sgws.yml` is the full example.
`make build <lab> limit=storagegrid` adds a grid to a running lab.

## Variables (defaults/main.yml)

| Variable | Default | |
|---|---|---|
| `sg_version` | `ovf_version`, else `12.0.0` | picks `files/StorageGRID-Webscale-<version>/vsphere` |
| `sg_grid_name` | `lab_name` | |
| `sg_site_name` | `lab` | |
| `sg_ntp_servers` | the lab network's `gateway` | pfSense. Not the Windows DC: it runs on its local clock, and chrony rejects it, so the install waits for NTP forever |
| `sg_dns_servers` | the lab network's first `dns` | |
| `sg_grid_networks` | the lab LAN | |
| `sg_s3_endpoint_name` / `_port` | `S3` / `10443` | |
| `sg_tenants` | `[]` | S3 tenant accounts: `name`, `buckets`, `quota_gb` |
| `sg_workdir` | `/root/storagegrid` | on the runner |
| `sg_install_timeout` | `7200` | seconds |

Needs the unpacked VMware archive (`files/StorageGRID-Webscale-12.0.0/vsphere`, which includes
`configure-storagegrid.py` and `NLF000000.txt`).
On Proxmox the nodes are containers on a Linux host (see deploy_ovf_storagegrid), and the role uses
the RPM archive instead (`files/StorageGRID-Webscale-12.0.0/rpms`). `inventories/lab_pve_sgws.yml`
is the example; it builds the grid through stage 2.

## Rebuilding a grid

`make build <lab> limit=storagegrid state=force` redeploys the nodes. Delete
`/root/storagegrid/<lab>.installed` on the runner first, or the install is skipped.

Grid Manager: `https://<admin node>/`, user `root`, the lab password. S3:
`https://<gateway node>:10443/`.
