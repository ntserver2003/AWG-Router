"""Fork only (FORK.md): with no clientName in clientsTable, the panel names a client by its `#_Name = <name>`.

amneziawg-installer and the bots on top of it (awgram) write that line right after the client's [Peer]
and never touch clientsTable, so their clients showed up in the panel without a name."""
import os
import sys
import tempfile
import unittest
from types import SimpleNamespace

os.environ.setdefault("DATA_DIR", tempfile.mkdtemp())
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from app import awgserver  # noqa: E402
from app.users import ServerManager  # noqa: E402

K1 = "HIgo9xNzJMWLKASShiTqIybxZ0U3wGLiUeJ1PKf8ykw="
K2 = "yAnz5TF+lXXJte14tji3zlMNq+hd2rYUIgJBgB3fBmk="
K3 = "Y+m1JcLUzvJW7JMvhLDEtF2X9r7wYADHHV355wLntQY="

SERVER = f"""[Interface]
PrivateKey = {K2}
Address = 10.8.1.1/24
ListenPort = 443

[Peer]
#_Name =  alice phone
PublicKey = {K1}
AllowedIPs = 10.8.1.2/32

[Peer]
PublicKey = {K3}
AllowedIPs = 10.8.1.3/32
"""


def panel(conf: str, rows: list[dict]) -> list[dict]:
    """list_clients on a server config and clientsTable, as the panel reads them."""
    files = {"conf": conf, "table": awgserver.render_clients_table(rows)}
    t = SimpleNamespace(conf_path="conf", clients_table_path="table", read_file=files.get, dump=dict)
    sm = ServerManager(SimpleNamespace(store=SimpleNamespace(peek=lambda f: set())))
    return {c["public_key"]: c["name"] for c in sm.list_clients(t)}


class PeerNameTest(unittest.TestCase):
    def test_comment_only(self):
        self.assertEqual(panel(SERVER, [])[K1], "alice phone")
        self.assertEqual(ServerManager._name([], K1, awgserver.parse(SERVER)), "alice phone")
        # a client disabled in the panel keeps its name: `# #_Name = …`
        sc = awgserver.parse(SERVER)
        sc.peer(K1).enabled = False
        self.assertEqual(panel(sc.render(), [])[K1], "alice phone")

    def test_clients_table_wins(self):
        rows = [{"clientId": K1, "userData": {"clientName": "Alice"}}]
        self.assertEqual(panel(SERVER, rows)[K1], "Alice")
        self.assertEqual(ServerManager._name(rows, K1, awgserver.parse(SERVER)), "Alice")

    def test_neither_keeps_old_behaviour(self):
        self.assertEqual(panel(SERVER, [])[K3], "")
        self.assertEqual(ServerManager._name([], K3, awgserver.parse(SERVER)), K3[:8])
        self.assertEqual(panel(SERVER.replace("#_Name =  alice phone", "#_Name = "), [])[K1], "")


if __name__ == "__main__":
    unittest.main()
