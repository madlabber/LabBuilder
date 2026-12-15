# configure_dns

Sets up the lab's DNS once, on the lab's DNS server, right after the DC is built ("Configure DNS" in `main.yml`).

1. **Collects the records from the whole inventory:**
   - every host with an `ip_address`;
   - each ONTAP cluster name (`cluster_name` → `cluster_mgmt_ip`);
   - each HA partner (`partner` → `partner_ip`);
   - any `extra_dns_records` on a host (`[ { name: vme, ip: 192.168.0.30 } ]`), for VMs no play builds.

   The first entry for a name wins.
2. **Runs the backend for `dns_server_type`** (`tasks/<type>.yml`). Today that's `windows`, the lab's domain controller with AD-integrated DNS. On that server it:
   - adds the reverse lookup zone for the lab network, and one for each network in `dns_reverse_zones`;
   - forwards outside lookups to the lab gateway;
   - takes the DC's time from `dc_ntp_servers`, the lab gateway by default (w32tm). A DC on its own clock reports about 10 s of root dispersion, and NTP clients such as StorageGRID reject it. Only for a DC in this lab, not a stage 2 lab's outer DC;
   - adds an A and a PTR record for each name, a batch at a time (`dns_records_per_call`);
   - checks that every name resolves on the server: each A record, and each PTR inside one of those zones.
3. **Reports problems as warnings.** The lab goes on, because its DNS may be hosted on something this role can't manage yet. The missing names are also written to `C:\Windows\Temp\labbuilder-dns.txt` on the DC.

**How the PowerShell reaches the server:**
- **Directly, over WinRM,** when the server answers on port 5985 from where LabBuilder runs (`tasks/run_ps/winrm.yml`). That's the case in a stage 2 lab: LabBuilder runs on the lab runner, next to the outer lab's DC. A stage 2 blueprint has no DC of its own, so the server is its lab network's `dns`, unless that's the lab gateway: pfSense DNS can't be managed yet, so WinRM isn't tried there. It logs in as `Administrator` with the lab password; set `dns_username` and `dns_password` when the server is in another domain. This needs only `pywinrm`, which the lab runner now gets.
- **Otherwise, through the platform's guest tools:** VMware Tools (vCenter or a standalone ESXi host) or the QEMU guest agent (Proxmox), in `tasks/run_ps/vmw.yml` and `tasks/run_ps/pve.yml`. This needs the server to be a VM in this lab.

| Variable | Default | |
|---|---|---|
| `dns_server` | `lab_domain_controller` | inventory host of the DNS server |
| `dns_server_address` | the DC's `ip_address`, else the lab network's first `dns` | where WinRM is tried |
| `dns_winrm_port` | 5985 | |
| `dns_username`, `dns_password` | `Administrator`, `lab_password` | the WinRM login |
| `dns_server_type` | `windows` | the backend; `gateway` (pfSense) is next |
| `dns_zone` | `lab_domain_name` | forward zone |
| `dns_network` | the lab network's `cidr` | its reverse zone |
| `dns_reverse_zones` | `[]` | more reverse zones, e.g. `[ 192.168.10.0/24 ]` |
| `dns_forwarder` | the lab network's `gateway` | where outside lookups go |
| `dc_ntp_servers` | the lab network's `gateway` | the DC's time source; e.g. `[ pool.ntp.org ]`, or `[]` to leave it |
| `dns_records_per_call` | 15 | records per PowerShell call |
| `dns_retries`, `dns_delay` | 10, 30 | while the DC's DNS starts up |

A new backend is a `tasks/<type>.yml` that uses `dns_records` and adds to `dns_warnings`.
