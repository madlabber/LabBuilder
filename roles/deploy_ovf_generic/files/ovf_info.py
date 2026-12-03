#!/usr/bin/env python3
"""Read an OVA's (or OVF's) descriptor and print what it asks for, as JSON.

Usage: ovf_info.py OVA_OR_OVF [DEPLOYMENT_OPTION] [PROPERTIES_JSON]

Only the .ovf is read; an OVA's disks stay packed. With a deployment option (else the OVF's
default one), hardware items for other options are left out, as vCenter does. PROPERTIES_JSON
(the properties being set) fills disk sizes given as ${property}. The result:
  name, ovf (the descriptor's name), options, default_option, option
  cpus, cores_per_socket, memory_mb, firmware ("bios" or "efi")
  disks: [{bus, index, file, capacity_bytes}]  bus is ide/sata/scsi; index is the Proxmox
         slot (ide0-3 from controller and unit, sata/scsi in OVF order); file is the disk's
         file in the OVA, or null for an empty disk
  cdroms, nics: [{network, model, pci_slot}], scsi_model (the first SCSI controller's Proxmox scsihw)
  properties: [{key, type, default, configurable, label}]
  needs_fix: true when a VirtualSystem's Info/Name come after its sections (fix_ovf.py)
"""
import json
import re
import sys
import tarfile
import xml.etree.ElementTree as ET

OVF = 'http://schemas.dmtf.org/ovf/envelope/1'
RASD = 'http://schemas.dmtf.org/wbem/wscim/1/cim-schema/2/CIM_ResourceAllocationSettingData'
VSSD = 'http://schemas.dmtf.org/wbem/wscim/1/cim-schema/2/CIM_VirtualSystemSettingData'
VMW = 'http://www.vmware.com/schema/ovf'


def q(ns, tag):
    return '{%s}%s' % (ns, tag)


def attr(el, name, default=None):
    """An attribute in the OVF namespace (or without one, as some tools write them)."""
    return el.get(q(OVF, name), el.get(name, default))


def read_descriptor(path):
    if path.lower().endswith('.ovf'):
        return path, open(path, 'rb').read()
    with tarfile.open(path) as tar:
        member = next(m for m in tar.getmembers() if m.name.lower().endswith('.ovf'))
        return member.name, tar.extractfile(member).read()


def to_bytes(value, units):
    """ovf:capacity with ovf:capacityAllocationUnits such as 'byte * 2^30'."""
    value = int(value)
    units = (units or 'byte').replace(' ', '').lower()
    m = re.fullmatch(r'byte(?:\*(\d+)\^(\d+))?', units)
    if m:
        return value * (int(m.group(1)) ** int(m.group(2)) if m.group(1) else 1)
    named = {'kilobytes': 2**10, 'kb': 2**10, 'megabytes': 2**20, 'mb': 2**20, 'gigabytes': 2**30, 'gb': 2**30}
    if units in named:
        return value * named[units]
    raise SystemExit('error: unknown capacity units %r' % units)


def memory_mb(value, units):
    return to_bytes(value, units or 'byte * 2^20') // 2**20


def nic_model(subtype):
    s = (subtype or '').lower()
    for key, model in (('vmxnet', 'vmxnet3'), ('e1000e', 'e1000e'), ('e1000', 'e1000'), ('pcnet', 'pcnet'), ('virtio', 'virtio')):
        if key in s:
            return model
    return 'e1000'


SCSI_MODELS = {'lsilogic': 'lsi', 'lsilogicsas': 'lsi', 'virtualscsi': 'pvscsi', 'buslogic': 'lsi', 'virtio': 'virtio-scsi-pci'}


def main():
    path = sys.argv[1]
    wanted = sys.argv[2] if len(sys.argv) > 2 and sys.argv[2] else None
    given = json.loads(sys.argv[3]) if len(sys.argv) > 3 and sys.argv[3] else {}
    ovf_name, raw = read_descriptor(path)
    root = ET.fromstring(raw)

    systems = root.findall(q(OVF, 'VirtualSystem'))
    if not systems:
        raise SystemExit('error: no VirtualSystem (a VirtualSystemCollection, a vApp, is not supported)')
    vs = systems[0]

    props = []
    for ps in vs.iter(q(OVF, 'ProductSection')):
        cls, inst = attr(ps, 'class'), attr(ps, 'instance')
        for p in ps.iter(q(OVF, 'Property')):
            key = '.'.join(x for x in (cls, attr(p, 'key'), inst) if x)
            label = p.find(q(OVF, 'Label'))
            props.append({'key': key, 'short_key': attr(p, 'key'), 'type': attr(p, 'type'), 'default': attr(p, 'value', ''),
                          'configurable': (attr(p, 'userConfigurable') or '').lower() == 'true',
                          'label': (label.text or '').strip() if label is not None else '',
                          # a value per deployment option: <Value ovf:configuration="small" ovf:value="s"/>
                          '_values': {attr(v, 'configuration'): attr(v, 'value', '') for v in p.findall(q(OVF, 'Value'))}})

    def resolve(value):
        """A disk capacity may be ${property}: the value given for it, else its default."""
        m = re.fullmatch(r'\$\{(.+)\}', value or '')
        if not m:
            return value
        p = next((p for p in props if m.group(1) in (p['key'], p['short_key'])), None)
        if p is None:
            raise SystemExit('error: disk capacity refers to unknown property %s' % m.group(1))
        return str(given.get(p['key'], given.get(p['short_key'], p['default'])))

    # deployment options
    options, default = [], None
    for c in root.iter(q(OVF, 'Configuration')):
        options.append(attr(c, 'id'))
        if (attr(c, 'default') or '').lower() == 'true':
            default = attr(c, 'id')
    default = default or (options[0] if options else None)
    option = wanted or default
    if options and option not in options:
        raise SystemExit('error: deployment option %r not in %s' % (option, options))
    for p in props:
        values = p.pop('_values')
        if option in values:
            p['default'] = values[option]

    def in_option(el):
        conf = attr(el, 'configuration')
        return conf is None or option is None or option in conf.split()

    # files and disks
    files = {attr(f, 'id'): f for f in root.iter(q(OVF, 'File'))}
    disk_defs = {attr(d, 'diskId'): d for d in root.iter(q(OVF, 'Disk'))}

    hw = vs.find(q(OVF, 'VirtualHardwareSection'))
    items = [i for i in hw if i.tag in (q(OVF, 'Item'), q(OVF, 'StorageItem'), q(OVF, 'EthernetPortItem')) and in_option(i)]

    def rasd(item, tag):
        for ns in (RASD, 'http://schemas.dmtf.org/wbem/wscim/1/cim-schema/2/CIM_StorageAllocationSettingData',
                   'http://schemas.dmtf.org/wbem/wscim/1/cim-schema/2/CIM_EthernetPortAllocationSettingData'):
            el = item.find(q(ns, tag))
            if el is not None:
                return (el.text or '').strip()
        return ''

    controllers, cpus, mem, disks, cdroms, nics = {}, 1, 0, [], [], []
    for it in items:
        rt = rasd(it, 'ResourceType')
        if rt == '3':
            cpus = int(rasd(it, 'VirtualQuantity') or 1)
        elif rt == '4':
            mem = memory_mb(rasd(it, 'VirtualQuantity'), rasd(it, 'AllocationUnits'))
        elif rt in ('5', '6', '20', '35'):          # IDE, SCSI (parallel), SATA, SAS/NVMe
            bus = {'5': 'ide', '6': 'scsi', '20': 'sata', '35': 'scsi'}[rt]
            controllers[rasd(it, 'InstanceID')] = {'bus': bus, 'address': int(rasd(it, 'Address') or 0),
                                                    'subtype': rasd(it, 'ResourceSubType').lower()}
        elif rt == '10':
            # the PCI slot VMware gives it (Linux names the NIC ens<slot> there), if the OVF pins one
            slot = next((c.get(q(VMW, 'value')) for c in it.iter(q(VMW, 'Config'))
                         if c.get(q(VMW, 'key')) == 'slotInfo.pciSlotNumber'), None)
            nics.append({'network': rasd(it, 'Connection'), 'model': nic_model(rasd(it, 'ResourceSubType')),
                         'pci_slot': int(slot) if slot and slot.isdigit() else None})

    # disks and CD-ROMs need their controllers, which may come after them
    for it in items:
        rt = rasd(it, 'ResourceType')
        if rt not in ('15', '16', '17'):
            continue
        ctrl = controllers.get(rasd(it, 'Parent'))
        if ctrl is None:
            raise SystemExit('error: device %r has no controller' % rasd(it, 'ElementName'))
        dev = {'bus': ctrl['bus'], 'address': ctrl['address'], 'unit': int(rasd(it, 'AddressOnParent') or 0)}
        if rt in ('15', '16'):
            cdroms.append(dev)
            continue
        ref = rasd(it, 'HostResource')                   # ovf:/disk/<diskId> or ovf:/file/<fileId>
        kind, _, ident = ref.replace('ovf:/', '').partition('/')
        d = disk_defs.get(ident) if kind == 'disk' else None
        f = files.get(attr(d, 'fileRef')) if d is not None else files.get(ident)
        if f is not None and (attr(f, 'compression') or attr(f, 'chunkSize')):
            raise SystemExit('error: compressed or split disk files are not supported yet (%s)' % attr(f, 'href'))
        dev['file'] = attr(f, 'href') if f is not None else None
        dev['capacity_bytes'] = to_bytes(resolve(attr(d, 'capacity')), attr(d, 'capacityAllocationUnits')) if d is not None else int(attr(f, 'size') or 0)
        disks.append(dev)

    # Proxmox slots: IDE keeps the drive's place (ide0-3); SATA and SCSI number the drives in order
    for dev in disks + cdroms:
        if dev['bus'] == 'ide':
            dev['index'] = dev['address'] * 2 + dev['unit']
    for bus in ('sata', 'scsi'):
        devs = sorted([d for d in disks + cdroms if d['bus'] == bus], key=lambda d: (d['address'], d['unit']))
        for n, d in enumerate(devs):
            d['index'] = n
    if any(d['index'] > 3 for d in disks + cdroms if d['bus'] == 'ide'):
        raise SystemExit('error: an IDE drive is beyond ide3')

    scsi = next((c for c in controllers.values() if c['bus'] == 'scsi'), None)
    scsi_model = SCSI_MODELS.get(scsi['subtype'], 'lsi') if scsi else None

    # vmw:CoresPerSocket and vmw:Config firmware
    cores = cpus
    for el in hw.iter(q(VMW, 'CoresPerSocket')):
        cores = int((el.text or '').strip() or cpus)
    firmware = 'bios'
    for el in hw.iter(q(VMW, 'Config')):
        if el.get(q(VMW, 'key')) == 'firmware' and el.get(q(VMW, 'value'), '').lower() == 'efi':
            firmware = 'efi'

    name_el = vs.find(q(OVF, 'Name'))
    # the same test as fix_ovf.py: Info, then Name, must come before the VirtualSystem's sections
    needs_fix = False
    for system in systems:
        tags = [c.tag for c in system]
        head = sorted((t for t in tags if t in (q(OVF, 'Info'), q(OVF, 'Name'))), key=lambda t: 0 if t.endswith('Info') else 1)
        needs_fix = needs_fix or tags[:len(head)] != head

    print(json.dumps({
        'name': (name_el.text or '').strip() if name_el is not None else attr(vs, 'id'),
        'ovf': ovf_name, 'options': options, 'default_option': default, 'option': option,
        'cpus': cpus, 'cores_per_socket': cores, 'memory_mb': mem, 'firmware': firmware,
        'disks': disks, 'cdroms': cdroms, 'nics': nics, 'scsi_model': scsi_model,
        'properties': props, 'needs_fix': needs_fix,
    }, indent=1))


main()
