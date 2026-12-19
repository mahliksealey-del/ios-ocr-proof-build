"""Verify generic proof device binaries and bundle metadata before publishing."""
import pathlib
import plistlib
import subprocess
import sys

host = pathlib.Path(sys.argv[1])
extension = host / "PlugIns" / "CaptureBroadcast.appex"
for bundle, expected_id, expected_type in (
    (host, "com.ocrproof.capturelab", "APPL"),
    (extension, "com.ocrproof.capturelab.broadcast", "XPC!"),
):
    with (bundle / "Info.plist").open("rb") as file:
        info = plistlib.load(file)
    for key in ("CFBundleName", "CFBundleExecutable", "CFBundleIdentifier",
                "CFBundlePackageType", "CFBundleInfoDictionaryVersion",
                "CFBundleVersion", "CFBundleShortVersionString"):
        value = info.get(key)
        assert isinstance(value, str) and value and "$(" not in value, (bundle, key, value)
    assert info["CFBundleIdentifier"] == expected_id
    assert info["CFBundlePackageType"] == expected_type
    executable = bundle / info["CFBundleExecutable"]
    assert executable.is_file()
    archs = subprocess.check_output(["lipo", "-archs", str(executable)], text=True).split()
    assert "arm64" in archs, archs
    platform = subprocess.check_output(["xcrun", "vtool", "-show-build", str(executable)], text=True)
    assert "platform IOS" in platform and "IOSSIMULATOR" not in platform, platform
    assert not (bundle / "embedded.mobileprovision").exists()
    assert not (bundle / "_CodeSignature").exists()
    if bundle == extension:
        point = info["NSExtension"]
        assert point["NSExtensionPointIdentifier"] == "com.apple.broadcast-services-upload"
        assert point["NSExtensionPrincipalClass"].endswith(".SampleHandler")
        assert point["RPBroadcastProcessMode"] == "RPBroadcastProcessModeSampleBuffer"
    print(f"PASS {expected_id} {info['CFBundleShortVersionString']} {archs}; device iOS, unsigned packaging, metadata verified")
print("PASS: embedded ReplayKit extension present; no provisioning profile or bundle signature.")
