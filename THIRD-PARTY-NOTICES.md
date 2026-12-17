# Third-party notices

This repository contains documentation, scripts and source diffs only. It does not
bundle Whisky, Wine, DXVK, Apple GPTK/D3DMetal, Steam or any game files.

## Whisky and the engine

- **Whisky** (frankea/Whisky community fork): https://github.com/frankea/Whisky — GPL-3.0.
- **winecx-gptk** (frankea/winecx-gptk): https://github.com/frankea/winecx-gptk — Wine is
  licensed under LGPL-2.1-or-later. The fix referenced here is PR #9, commit
  `46940ae5c78dd01c34c6b8186776c2ed68a6a127`.
- **Wine Libraries v4.9.0-beta.1** is downloaded from the Whisky release page at install
  time; it is not stored in this repository.

The upstream engine also bundles components such as DXVK (zlib), DXMT and MoltenVK
(Apache-2.0 for MoltenVK) with their own licenses. Downloading the engine from its
official release is the easiest way to ensure all notices are kept intact. If a future
version of this repository redistributes the engine, it must carry the corresponding
licenses and source-offer notices.

## Apple Game Porting Toolkit / D3DMetal

Not included and not redistributed. Apple's Game Porting Toolkit and D3DMetal are
proprietary. Users who want the D3DMetal backend must obtain it themselves through
Apple's / Whisky's supported import flow.

## Game screenshots

The screenshots under `docs/images/` show gameplay and belong to the game's respective
rights holders. They are included here for technical commentary and documentation of the
rendering fix. If a rights holder would like them removed, please open an issue.

## Experimental patches

`research/proposed-fix-nv12.patch` and `research/proposed-fix-mfplat-nv12.patch` are
our own source diffs against Wine's LGPL-2.1-or-later codebase. They are provided for
historical/reference purposes and are superseded by the upstream fix. If you reuse the
diffs in a Wine tree, follow Wine's LGPL-2.1-or-later terms.

## Repository text

Unless otherwise stated, the documentation and scripts in this repository are released
under the MIT License (see `LICENSE`). Copyright in the upstream names, projects and
screenshots remains with their respective owners.
