MLSIEMENS is a Matlab package for entities related to Siemens medical imaging products.  Its classes represent scanners, scanner-specific data, calibration data, published methodologies, registry singletons, abstractions, and interfaces.  

Folder __data__ contains regression models, calibration documents, and misc. desiderata for unit testing.

Folder __src__:

Folder __test__:

## Site configuration

Tables and identifiers that name subjects, sessions or acquisition files are not tracked in this repository.  `mlsiemens.SiteConfig` finds them in one folder outside it, named by the environment variable `MLSIEMENS_SITE_CONFIG` (default `~/.mlsiemens`):

- `crosscal_phantoms.csv`, the cross-calibration phantom table read by `mlsiemens.BrainMoCoBuilder.read_crosscal_manifest()`.  `data/crosscal_phantoms.example.csv` shows its columns with made-up rows.
- `examples.csv`, with columns `key,value`, holding the identifiers that on-site tests and utilities refer to by key, e.g. `mlsiemens.SiteConfig.id("sub_01")`.

A missing file or key is an error that names it (`mlsiemens:SiteConfigNotFound`, `mlsiemens:SiteConfigKeyNotFound`); tests that need the site's own files are filtered, not passed, where they are absent.
