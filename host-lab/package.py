#!/usr/bin/env python3
"""Generic consent-based ReplayKit downstream package experiment, AGPL-3.0."""
import argparse, hashlib, json, plistlib, shutil, zipfile
from pathlib import Path
p=argparse.ArgumentParser()
p.add_argument("original",type=Path); p.add_argument("extension",type=Path)
p.add_argument("output",type=Path); p.add_argument("--sha256",required=True)
a=p.parse_args()
def sha(data): return hashlib.sha256(data).hexdigest()
assert sha(a.original.read_bytes()) == a.sha256, "Upstream digest mismatch"
with zipfile.ZipFile(a.original) as src:
    names=src.namelist()
    assert len(names)==len(set(names)), "Duplicate ZIP entry"
    hosts=[n for n in names if n.startswith("Payload/") and n.endswith(".app/Info.plist") and n.count("/")==2]
    assert len(hosts)==1, hosts
    root=hosts[0].rsplit("/",1)[0]+"/"
    host=plistlib.loads(src.read(hosts[0]))
    prefix=root+"PlugIns/CaptureBroadcast.appex/"
    assert not any(n.startswith(prefix) for n in names)
    extension=plistlib.loads((a.extension/"Info.plist").read_bytes())
    extension["CFBundleIdentifier"]=host["CFBundleIdentifier"]+".CaptureBroadcast"
    for key in ("CFBundleVersion","CFBundleShortVersionString"):
        extension[key]=host[key]
    assert extension["NSExtension"]["NSExtensionPointIdentifier"]=="com.apple.broadcast-services-upload"
    assert extension["NSExtension"]["RPBroadcastProcessMode"]=="RPBroadcastProcessModeSampleBuffer"
    assert extension["NSExtension"]["NSExtensionPrincipalClass"]=="CaptureBroadcast.SampleHandler"
    assert (a.extension/extension["CFBundleExecutable"]).is_file()
    additions={}
    for f in a.extension.rglob("*"):
        if f.is_file():
            assert not f.is_symlink()
            rel=f.relative_to(a.extension).as_posix()
            assert "_CodeSignature" not in rel and rel!="embedded.mobileprovision"
            additions[prefix+rel]=plistlib.dumps(extension,fmt=plistlib.FMT_BINARY) if rel=="Info.plist" else f.read_bytes()
    assert a.original.resolve()!=a.output.resolve()
    shutil.copyfile(a.original,a.output)
    with zipfile.ZipFile(a.output,"a",compression=zipfile.ZIP_DEFLATED) as dst:
        for n,data in additions.items():
            info=zipfile.ZipInfo(n)
            info.create_system=3
            info.external_attr=(0o100755 if n.endswith("/"+extension["CFBundleExecutable"]) else 0o100644)<<16
            info.compress_type=zipfile.ZIP_DEFLATED
            dst.writestr(info,data)
    with zipfile.ZipFile(a.output) as dst:
        assert dst.testzip() is None
        assert set(dst.namelist())-set(names)==set(additions)
        assert all(dst.read(n)==src.read(n) for n in names), "Original bytes changed"
        assert all(dst.getinfo(n).external_attr==src.getinfo(n).external_attr and dst.getinfo(n).header_offset==src.getinfo(n).header_offset for n in names), "Original entry metadata changed"
        for n in additions: assert dst.read(n)==additions[n]
        manifest={"upstream_sha256":a.sha256,"candidate_sha256":sha(a.output.read_bytes()),"original_entries_unchanged":len(names),"added_entries":sorted(additions),"host_bundle_id":host["CFBundleIdentifier"],"host_version":host["CFBundleShortVersionString"],"host_build":host["CFBundleVersion"],"host_extensions":[n for n in names if n.startswith(root+"PlugIns/") and n.endswith(".appex/Info.plist")],"capture_bundle_id":extension["CFBundleIdentifier"],"capture_extension_point":extension["NSExtension"]["NSExtensionPointIdentifier"],"signing":"NOT SIGNED OR DEVICE VERIFIED; DO NOT INSTALL","upstream_source":"https://github.com/LiveContainer/LiveContainer/tree/e370a92dfc03ce109ebce00ed4a7cfc64ad1c801"}
        print(json.dumps(manifest,indent=2))
        a.output.with_suffix(".verification.json").write_text(json.dumps(manifest,indent=2)+"\n")
