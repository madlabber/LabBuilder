This role is a planning stub.

Here's the workflow:
- check if vcenter is reachable directly, is so run the tasks direct
- if not, check if it is reachable using the ssh_jumphost via the gateway wan ip, if that works, run the tasks via the ssh proxyjump
- if neither options works, end the play

Once a connection method is established:
- create any defined datastore
- create any defined clusters
- enable ha and drs if specified
- add esx hosts to the corresponding clusters, accepting any thumbprint

This workflow should be functional on both VMW and PVE hosting environments with varying methods of determining the gateway wan IP.


