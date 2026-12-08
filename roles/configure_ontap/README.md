# configure_ontap

Configures ONTAP clusters as shared storage once everything is built: data aggregates, SVMs, LIFs,
the NFS service, export policies and volumes. main.yml runs it for each host in the
`ontap_clusters` group, after the lab runner is set up and before Configure vSphere, so the
datastores that role mounts (`nfs_datastores`) are already exported. Reruns leave what's already
there alone.

A host in `ontap_clusters` is a cluster, not a VM: a sim or ONTAP Select cluster built in the same
lab, or a physical cluster. Its `ip_address` is the cluster management address.

## Inventory

The minimum for an NFS datastore:

```yaml
ontap_clusters:
  hosts:
    cluster01:
      ip_address: 192.168.0.110          # cluster management
      aggregate_auto_provision: true     # a new sim has no data aggregate
      svms:
        - name: svm_nfs01
          lifs:
            - { name: lif_nfs01, address: 192.168.0.115 }
          volumes:
            - { name: ds01, size: 100 }  # exported at /ds01
```

Everything a cluster can set (`inventories/test/configure_ontap.yml` uses most of it):

| Setting | Default | |
|---|---|---|
| `ip_address` | required | cluster management address |
| `username`, `password` | `admin`, `lab_password` | the login the sim build sets |
| `nodes` | none | node names the cluster should have. One that is up but in no cluster yet is added to it; the rest of the role then waits for it. For a build that leaves nodes out, such as a second HA pair of sims |
| `license_keys` | none | 28-character license keys, installed before anything else is configured. See Licenses below |
| `license_files` | none | NetApp License Files (NLF) to install: a file name in the files folder, or a full path |
| `aggregates` | none | data aggregates laid out by hand: `name`, `node`, `disk_count` (parity disks included), and optionally `raid_type`, `raid_size`, `disk_class`. One that exists is left alone; a larger `disk_count` adds disks |
| `aggregate_auto_provision` | `false` | when the cluster has no data aggregate, create the ones ONTAP recommends from its spare disks. Off by default, so a cluster's disks are never taken unasked |
| `broadcast_domains` | none | `name`, `ports` (`node:port`), `ipspace` (`Default`): ports to put in a broadcast domain first |
| `lifs` | none | cluster LIFs, such as intercluster: `name`, `address`, and optionally `netmask`, `home_node`, `home_port`, `ipspace` (`Default`), `service_policy` (`default-intercluster`) |
| `svms` | none | see below |
| `extra_commands` | none | ONTAP command lines run over SSH after everything else, in order, as on the sim role. They run on every build, so use commands that are safe to repeat. The first one ONTAP answers with `Error:` stops the run. Nothing answers a prompt, so start a command that asks for confirmation with `set -confirmations off;` |

Each SVM:

| Setting | Default | |
|---|---|---|
| `name` | required | |
| `allowed_protocols` | `["nfs"]` | |
| `aggr_list` | every data aggregate | aggregates the SVM may use |
| `dns_domains`, `dns_servers` | `lab_domain_name`, `lab_lan1_dns_ip` | |
| `nfs` | `{ v3: true, v4: true, v41: true }` | the NFS service is started when `nfs` is an allowed protocol |
| `lifs` | none | `name`, `address`, and optionally `netmask` (`lab_lan1_netmask`), `home_node` (the first node), `home_port` (`e0d`), `service_policy` (`default-data-files`) |
| `export_policies` | one rule on `default` | `name` and `rules`: `rule_index`, `client_match`, `ro_rule`, `rw_rule`, `super_user_security`, `protocol`. Omitted, the `default` policy gets one rule that lets the lab LAN (`lab_lan1_gateway`'s /24) read and write |
| `volumes` | none | `name`, and optionally `size` (100), `size_unit` (`gb`), `aggregate` (the first data aggregate), `junction_path` (`/<name>`), `export_policy` (`default`), `space_guarantee` (`none`), `snapshot_policy` (`default`), `unix_permissions` |

Role defaults (`defaults/main.yml`): `configure_ontap_wait` (1800 seconds for a cluster that is
still starting), `configure_ontap_home_port` (`e0d`), `configure_ontap_volume_size_gb` (100).

An ONTAP Select node has ports `e0a` to `e0c` and no `e0d`: set `configure_ontap_home_port: e0a` on
that cluster, or `home_port` on each LIF. Its one data disk becomes an aggregate with
`aggregate_auto_provision: true`.

## How it reaches the cluster

- If the cluster's port 443 answers from the machine running LabBuilder, the tasks run there.
- If not (the lab network is isolated), they run on the lab runner: the Ansible VM named by
  `lab_runner_hostname`, set up by `roles/configure_runner` just before this role. It has to be a
  host in the blueprint. LabBuilder reaches it at the gateway's WAN address (`tasks/lab_runner.yml`).
- If neither works, the cluster is skipped with a message.

The modules use ONTAP's REST API (`use_rest: always`), over HTTPS without certificate checks.

A cluster that was just built is waited for, up to `configure_ontap_wait`: first for its address to
answer, then until every node it lists has finished joining and every node the blueprint names
(`nodes`, `aggregates`, `home_node`, `broadcast_domains` ports) is one of them.

With `nodes`, each listed node is waited for until it is in the cluster or ONTAP reports it as
available to join (up, on the cluster network, in no cluster). An available node is added by its
cluster address, which ONTAP reports with it; the node is found by its name.

## Licenses

A sim gets its licenses when it is built (an `mfg_l_f` file in the files folder, or the sim role's
`license_file`), and ONTAP Select eval has them built in. `license_keys` and `license_files` are for
a cluster that needs more, or one LabBuilder did not build.

- `license_keys` are given to ONTAP on every run. A key the cluster already has changes nothing.
- `license_files` are read on the machine running LabBuilder and sent to ONTAP unchanged. ONTAP
  checks the file's signature and the cluster serial number in it.
- An ONTAP Select eval node does not take a Select capacity license: ONTAP refuses the file and
  points to ONTAP Select Deploy.
- Keep keys and license files out of the repository: set `license_keys` in a blueprint under
  `inventories/priv`, and keep license files in the files folder, which git ignores.

## Storage failover on a sim

A sim cluster can come up with storage failover off on every node, and a two-node one without
cluster HA. `extra_commands` turns them on:

```yaml
      extra_commands:
        - "cluster ha modify -configured true"             # a two-node cluster only
        - "storage failover modify -node * -enabled true"
```

- Both are safe to repeat.
- Leave the first out on a cluster of four nodes or more, and both on a single node: ONTAP answers
  with an error, which stops the run.

## Not done yet

- Protocols other than NFS: an SVM can allow them, but only the NFS service is set up.
- Removing anything: `state=absent` skips this role (a sim is removed with its VMs).

Author Information
------------------

Author: Sean Hatfield (github.com/madlabber)
Contributor: Allen (github.com/humbledgeeks)
