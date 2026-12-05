# Bake input (temporary)

Temporary split of the Cycles lightmap bake input `bake-real.blend`
(107,164,436 B, sha256
`4315594460e99c87f415b6ddc3bf6025976405d944517721262cde4a00e1e1bd`).

The single file is over the push-files blob limit, so it was gzipped
(55,505,448 B) and split into two chunks of <= 35 MB:

- `bake-real.blend.gz.part-00` — 31,457,280 B
- `bake-real.blend.gz.part-01` — 24,048,168 B

`.github/workflows/bake-lightmap.yml` reassembles them on the runner
(`cat part-*`, `gunzip`, then sha256 + size check) before baking.
Delete this directory once the bake is done and the baked GLB is in
the repo; it is not part of the Demo.
