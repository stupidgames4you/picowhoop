"""Make iloader request Apple's HealthKit capability for PicoWhoop.

Usage: patch.py <iloader checkout> <isideload crate>
"""
import json
import pathlib
import sys

app, lib = map(pathlib.Path, sys.argv[1:])


def edit(path, old, new):
    text = path.read_text(encoding="utf-8").replace("\r\n", "\n")
    assert text.count(old) == 1, (str(path), text.count(old), old)
    path.write_text(text.replace(old, new), encoding="utf-8", newline="\n")


# The memory-limit call, copied to ask for HealthKit instead.
ids = lib / "src/dev/app_ids.rs"
text = ids.read_text(encoding="utf-8").replace("\r\n", "\n")
start = text.index("    async fn add_increased_memory_limit(")
end = text.index("\n    }\n", start) + len("\n    }\n")
health = (
    text[start:end]
    .replace("add_increased_memory_limit", "add_healthkit")
    .replace("INCREASED_MEMORY_LIMIT", "HEALTHKIT")
    .replace("increased memory entitlement", "HealthKit")
)
assert health.count("HEALTHKIT") == 1
ids.write_text(text[:end] + "\n" + health + text[end:], encoding="utf-8", newline="\n")

side = lib / "src/sideload/sideloader.rs"
edit(
    side,
    """                    .add_increased_memory_limit(&team, app_id)
                    .await?;
            }
""",
    """                    .add_increased_memory_limit(&team, app_id)
                    .await?;
            }

            if main_bundle_id == "com.picowhoop.app" && app_id.identifier == main_app_id_str {
                self.dev_session.add_healthkit(&team, app_id).await?;
            }
""",
)
edit(
    side,
    """        let mut provisioning_profiles: Vec<(String, Profile, Dictionary)> = Vec::new();
""",
    """        if main_bundle_id == "com.picowhoop.app" {
            let parsed =
                ProvisioningProfile::parse(main_provisioning_profile.encoded_profile.as_ref())?;
            let keys: Vec<String> = parsed.entitlements().keys().cloned().collect();
            info!("Apple granted: {}", keys.join(", "));
            if !keys.iter().any(|k| k == "com.apple.developer.healthkit") {
                bail!("Apple did not grant Health access. Granted: {}", keys.join(", "));
            }
        }

        let mut provisioning_profiles: Vec<(String, Profile, Dictionary)> = Vec::new();
""",
)

cargo = app / "src-tauri/Cargo.toml"
cargo.write_text(
    cargo.read_text(encoding="utf-8")
    + f'\n[patch.crates-io]\nisideload = {{ path = "{lib.resolve().as_posix()}" }}\n',
    encoding="utf-8",
)
conf = app / "src-tauri/tauri.conf.json"
data = json.loads(conf.read_text(encoding="utf-8"))
data["productName"] = "iloader-health"
data["app"]["windows"][0]["title"] = "iloader + Health (unofficial, for PicoWhoop)"
data["bundle"]["createUpdaterArtifacts"] = False
conf.write_text(json.dumps(data, indent=2), encoding="utf-8")
