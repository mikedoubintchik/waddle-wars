# Durable Drive snapshots

`drive_snapshot_state.py` performs **local file and state operations only**. It has
no network code, credentials, or upload capability. Keep its plan/state/receipts
outside managed worktrees. Media stays out of Git.

Use the already connected Google Drive tools for remote operations. The existing
iteration-10 uploader is a useful pattern, but its preflight is tied to that old
gallery and its verification did not hash remote image bytes.

## Plan and local validation

Create independent lossless ZIPs, each at most **60,000,000 bytes**. These are
standalone archives, not binary pieces of one larger ZIP. Preserve relative names
and include the content manifest. For each bundle, provide every contained file
in `members`; member names must be unique across the snapshot. If packaging
embeds separate manifests, give those manifests distinct relative names.

```json
{
  "schema": 1,
  "snapshot_id": "penguin-preservation-20261013-v1",
  "bundles": [{
    "key": "penguin-part-001.zip",
    "local_path": "/absolute/durable/package/penguin-part-001.zip",
    "sha256": "<64 lowercase hex characters>",
    "bytes": 12345,
    "mime_type": "application/zip",
    "members": [{
      "logical_path": "gallery/originals/example.png",
      "sha256": "<64 lowercase hex characters>",
      "bytes": 12000
    }]
  }]
}
```

`init` checks whole-bundle SHA256/size, ZIP member inventory, and each member's
decompressed SHA256/size. JSON, HTML, and Markdown jobs are also supported as
small non-archive snapshot documents; omit `members` for those.

```sh
python3 tools/qa/drive_snapshot_state.py init \
  --plan /absolute/durable/plan.json --state /absolute/durable/state.json \
  --folder-id VERIFIED_DRIVE_FOLDER_ID
python3 -m unittest discover -s tools/qa -p test_drive_snapshot_state.py -v
```

State writes use an exclusive file lock and atomic replacement. Reinitialization
requires exactly the same plan hash and folder. No tool responses, session
arguments, credential material, or signed download URLs are stored.

## Upload orchestration

Root coordinates uploads. Perform upload mutations sequentially; up to three
independent readbacks may run concurrently. Before uploading each job:

1. Run `verify-local --state STATE --key KEY`, then `attempt --state STATE --key KEY`.
2. Call `tools.mcp__codex_apps__google_drive_upload_file` with
   `{file_uri: absoluteLocalPath, file_name: key, mime_type, parent_folder_id}`.
3. Immediately persist a definite returned ID with
   `uploaded --state STATE --key KEY --drive-id RETURNED_ID`.
4. If upload outcome is uncertain or no definite ID was returned, record
   `failed --state STATE --key KEY --outcome unknown`. Reconcile that job by
   remote name/parent/raw hash before doing anything else. Repeating `attempt`
   is blocked; recording the reconciled definite ID is allowed. Use
   `--outcome definite` only when the response proves no upload occurred.

The helper accepts no error text. Keep provider errors and signed URLs out of
state and durable receipts. Resuming a job with a saved Drive ID needs readback,
not a new upload. Existing verified IDs are immutable; replacing an ID is refused.

## Exact remote readback

Read metadata with `google_drive_get_file_metadata` and match returned ID, title,
MIME, size and parent. The current connector omits provider checksum fields even
when requested, so metadata alone does not prove exact bytes. Large folder
listings can be partial; verify each specific ID instead.

Call:

```javascript
await tools.mcp__codex_apps__google_drive_fetch({
  url: verifiedDriveUrl,
  download_raw_file: true,
  include_base64: false
});
```

Use only that response's authenticated `file_uri`. Keep its temporary download
URL in memory; never print or save it. Hash the complete raw response in Node,
inside an async IIFE so simultaneous readbacks do not share temporary variables:

```javascript
await (async () => {
  const response = await fetch(authenticatedFileUri.download_url);
  if (!response.ok) throw Error('Raw readback failed: ' + response.status);
  const bytes = Buffer.from(await response.arrayBuffer());
  const {createHash} = await import('node:crypto');
  nodeRepl.write(JSON.stringify({
    bytes: bytes.length,
    sha256: createHash('sha256').update(bytes).digest('hex')
  }));
})();
```

Record only the resulting fixed values:

```sh
python3 tools/qa/drive_snapshot_state.py verified --state STATE --key KEY \
  --remote-sha256 HASH --remote-bytes SIZE --parent-id FOLDER_ID \
  --remote-name EXACT_NAME --remote-mime application/zip
```

A remote bundle SHA256 match proves the exact ZIP bytes. Combined with locally
verified member hashes, it covers every original member without downloading
each contained file separately. The immutable receipt records that mapping.

## Seal receipt; update CURRENT last

Once every bundle/document passes raw readback:

```sh
python3 tools/qa/drive_snapshot_state.py seal --state STATE \
  --receipt /absolute/durable/upload-receipt-v1.json
```

The receipt includes bundle Drive IDs, hashes, sizes, and member mappings. It
cannot be overwritten with different bytes. Sealing adds a reserved
`__receipt__` job; upload and verify that job using the same steps above. Use its
actual filename for upload and metadata name checks.

`current-ready --state STATE` fails until the sealed receipt also passes raw
readback. Its response provides the verified receipt Drive ID and SHA256.

Root then rereads the existing CURRENT file to detect another publisher, writes
a local CURRENT document naming the verified receipt ID and SHA256, and replaces
the same Drive file using `google_drive_update_file({fileId, file_uri, mime_type})`.
Do this **last**; preserve existing parent and sharing. The connector exposes no
conditional update header, so keep one coordinator and abort on conflicting
CURRENT changes. If no pointer exists, create it only after the same gate.

Read CURRENT back as raw bytes and verify its hash, then record:

```sh
python3 tools/qa/drive_snapshot_state.py current-verified --state STATE \
  --local-path /absolute/durable/CURRENT.md --drive-id CURRENT_ID \
  --remote-sha256 HASH --remote-bytes SIZE
```

No retention cleanup is authorized by this workflow. Preserve previous snapshots
and local copies until the user separately approves any cleanup.
