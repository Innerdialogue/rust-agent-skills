# Redactions, Filters, and Determinism in `insta`

## 1. JSON / YAML Field Redactions

Enable `features = ["json", "redactions"]` on `insta` to replace volatile fields by selector path:

```rust
insta::assert_json_snapshot!(payload, {
    ".request_id" => "[uuid]",
    ".created_at" => "[timestamp]",
    ".items[].updated_at" => "[timestamp]",
    ".tags" => insta::sorted_redaction(),
});
```

Dynamic redactions can still assert the *shape* of the redacted value before replacing it:

```rust
insta::assert_json_snapshot!(payload, {
    ".id" => insta::dynamic_redaction(|value, _path| {
        let s = value.as_str().expect("id must be a string");
        assert_eq!(s.len(), 36, "expected UUID length");
        "[uuid]"
    }),
});
```

## 2. Regex Filters for Plain-Text / CLI Snapshots

Enable `features = ["filters"]` to scrub volatile substrings (temp directories, durations, line numbers, ports) from plain-text snapshots:

```rust
#[test]
fn cli_output_redacts_temp_dir_and_duration() {
    let tmp = tempfile::tempdir().unwrap();
    let output = run_cli(tmp.path());

    insta::with_settings!({
        filters => vec![
            (r"\d+\.\d+ms", "[DURATION]"),
            (r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}", "[UUID]"),
        ],
    }, {
        insta::assert_snapshot!(output);
    });
}
```

Tip: When you already know the exact `tmp.path()` string, replace it with `output.replace(tmp.path().to_str().unwrap(), "<TMPDIR>")` before snapshotting — exact string replacement is simpler and avoids regex escaping bugs on Windows paths.

## 3. Sorting Maps Globally in `with_settings!`

```rust
insta::with_settings!({
    sort_maps => true,
}, {
    insta::assert_yaml_snapshot!(config_map);
});
```
