#!/usr/bin/env python3
# Print the vCenter OVF's guestinfo.cis.* properties and their default values
# as JSON, keyed without the "guestinfo.cis." prefix (the install-parameter names).
import json
import sys
import xml.etree.ElementTree as ET

OVF = '{http://schemas.dmtf.org/ovf/envelope/1}'
PREFIX = 'guestinfo.cis.'

props = {}
for prop in ET.parse(sys.argv[1]).iter(OVF + 'Property'):
    key = prop.get(OVF + 'key', '')
    if key.startswith(PREFIX):
        props[key[len(PREFIX):]] = prop.get(OVF + 'value') or ''
print(json.dumps(props))
