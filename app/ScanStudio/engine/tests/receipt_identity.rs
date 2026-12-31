//! Synthetic only. The discovery and render entry points must agree on slot identity.
use scanstudio_engine::parity::corpus::discover;
use std::fs;
use std::path::PathBuf;
use std::process::Command;

struct Fixture(PathBuf);
impl Fixture {
    fn new(names: &[&str]) -> Self {
        let id = getrandom::u64().unwrap();
        let fixture = Fixture(std::env::temp_dir().join(format!("slot-identity-{id}")));
        fs::create_dir(&fixture.0).unwrap();
        fs::create_dir(fixture.corpus()).unwrap();
        for name in names {
            fs::write(
                fixture
                    .corpus()
                    .join(format!("acceptance_slot{name}_receipt.json")),
                "{}",
            )
            .unwrap();
        }
        fixture
    }
    fn corpus(&self) -> PathBuf {
        self.0.join("corpus")
    }
}
impl Drop for Fixture {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

#[test]
fn duplicate_is_rejected_in_both_creation_orders() {
    for names in [["1", "01"], ["01", "1"], ["0001", "01"]] {
        let f = Fixture::new(&names);
        let error = discover(&f.corpus()).unwrap_err().to_string();
        assert!(error.contains("duplicate slot 1"), "{error}");
        for name in names {
            assert!(
                error.contains(&format!("acceptance_slot{name}_receipt.json")),
                "{error}"
            );
        }
    }
}

#[test]
fn distinct_numeric_slots_keep_their_source_names() {
    let f = Fixture::new(&["10", "2", "001", "256", "abc"]);
    let manifest = discover(&f.corpus()).unwrap();
    let ids: Vec<_> = manifest.slots.iter().map(|s| s.slot).collect();
    assert_eq!(ids, [1, 2, 10]);
    assert!(manifest.slots[0]
        .rgb_path
        .ends_with("acceptance_slot001.tif"));
    assert!(manifest.slots[1]
        .ir_path
        .ends_with("acceptance_slot2_IR.tif"));
}

#[test]
fn resolving_one_ambiguity_does_not_hide_a_second_one() {
    let f = Fixture::new(&["9", "09", "02", "2"]);
    assert!(discover(&f.corpus())
        .unwrap_err()
        .to_string()
        .contains("duplicate slot 2"));
    fs::remove_file(f.corpus().join("acceptance_slot2_receipt.json")).unwrap();
    assert!(discover(&f.corpus())
        .unwrap_err()
        .to_string()
        .contains("duplicate slot 9"));
    fs::remove_file(f.corpus().join("acceptance_slot9_receipt.json")).unwrap();
    assert_eq!(discover(&f.corpus()).unwrap().slots.len(), 2);
}

#[test]
fn every_command_refuses_before_writing_any_candidate() {
    let f = Fixture::new(&["1", "01"]);
    let dir = f.0.join("output");
    for executable in [
        env!("CARGO_BIN_EXE_render_ice_candidates"),
        env!("CARGO_BIN_EXE_render_color_candidates"),
        env!("CARGO_BIN_EXE_render_geometry_candidates"),
        env!("CARGO_BIN_EXE_parity"),
    ] {
        let out = Command::new(executable)
            .env("SCANSTUDIO_PARITY_CORPUS", f.corpus())
            .env("SCANSTUDIO_PARITY_CANDIDATES", &dir)
            .env_remove("SCANSTUDIO_PARITY_REFS")
            .output()
            .unwrap();
        assert_eq!(out.status.code(), Some(1));
        let text = String::from_utf8_lossy(&out.stderr);
        assert!(text.contains("duplicate slot 1"), "{executable} {text}");
        assert!(!dir.exists());
    }
}
