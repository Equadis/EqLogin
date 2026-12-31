"""Build dist/patch-K.mpq from src/ and the client's own GlueXML.toc.

    python tools/build.py --client D:/Octowow --equpdater <EqUpdater checkout>
"""
import argparse
import hashlib
import os
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NAME = "patch-K.mpq"
GLUE = "Interface\\GlueXML\\"

ap = argparse.ArgumentParser()
ap.add_argument("--client", required=True)
ap.add_argument("--equpdater", required=True)
args = ap.parse_args()
sys.path.insert(0, args.equpdater)
sys.path.insert(1, os.path.join(ROOT, "tools"))
import mpqfile                                  # noqa: E402
from equpdater.core import mpqwrite                # noqa: E402

data = os.path.join(args.client, "Data")
with mpqfile.ArchiveSet(mpqfile.client_load_order(data, exclude=[NAME])) as chain:
    toc = chain.read(GLUE + "GlueXML.toc").decode("latin-1")

lines = [ln for ln in toc.replace("\r\n", "\n").split("\n") if ln.strip()]
lines = [ln for ln in lines if ln.strip().lower() != "eqlogin.xml"] + ["EqLogin.xml"]
files = {GLUE + "GlueXML.toc": ("\r\n".join(lines) + "\r\n").encode("latin-1")}
for name in ("EqLogin.lua", "EqLoginOrder.lua", "EqLogin.xml"):
    with open(os.path.join(ROOT, "src", name), "rb") as f:
        files[GLUE + name] = f.read()
for name in ("EqLoginClear.tga", "EqLoginTrash.tga"):
    with open(os.path.join(ROOT, "src", name), "rb") as f:
        files[GLUE + name] = f.read()
files["(listfile)"] = "\r\n".join(files).encode("ascii")

os.makedirs(os.path.join(ROOT, "dist"), exist_ok=True)
out = os.path.join(ROOT, "dist", NAME)
blob = mpqwrite.build(files)
with open(out, "wb") as f:
    f.write(blob)
with mpqfile.Archive(out) as made:                  # read it back
    for name, content in files.items():
        assert made.read(name) == content, name
print(out, len(blob), hashlib.sha256(blob).hexdigest())
print("GlueXML.toc:", len(lines), "entries")

# The release EqUpdater installs: the archive and the DLL (tools\\build-dll.cmd).
release = os.path.join(ROOT, "dist", "EqLogin.zip")
with zipfile.ZipFile(release, "w", zipfile.ZIP_DEFLATED) as z:
    z.write(out, NAME)
    z.write(os.path.join(ROOT, "dist", "EqLogin.dll"), "EqLogin.dll")
print(release)
