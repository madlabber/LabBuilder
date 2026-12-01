# deploy_ovf_esxi (deprecated)

**Deprecated:** build nested ESXi hosts from the installer ISO with `roles/build_from_iso_esx`
(the `esx` group) instead. It's the better-supported path (VMware and Proxmox, `local_datastores`,
static addressing on a standalone ESXi host). This role still works for existing `nestedesx`
blueprints, but it gets no new features and may be removed later.

Deploys a nested ESXi host from an OVA (`nestedesx` group in main.yml).
