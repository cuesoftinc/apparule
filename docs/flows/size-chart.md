# Size-Chart Mapping for Exports

Spec for PLAT-004's "later: size-chart mapping" (prd.md §3), the second half of F2-9. It turns a saved measurement set into a
size label on a PDF or CSV export, using a chart the designer supplies. Status **[Specified 2026-12-10, not built]**: the
export itself (PDF and CSV) is specified in roadmap.md and api.md; this document adds the chart. Where the PRD, the data
model and the vault flow are silent the defaults below are marked **[Default]** and stay open to an owner ruling.

## 1. Scope

- **Input:** one saved measurement session (flows/vault.md §2; values stored in cm, never mutated) and one size chart.
- **Output:** a size label per chart, a status, and the per-measure sizes behind it, written into the export of that
  session. Nothing is stored on the session: the mapping is computed when the export is made.
- **Not in scope:** garment pattern making, grading rules, brand-supplied catalogues, ease and fit preferences, and any
  display of a size inside the vault, a client page or a post. **[Default]** A size shows only in an export until the owner
  rules otherwise, so no live screen changes.

## 2. Chart format

A chart is JSON (the same shape is read from a CSV import, §2.3). It belongs to a workspace, so a tailor's charts follow
their client book and nobody else sees them (RLS on `workspace_id`, as `customer`).

```json
{
  "name": "Atelier women's",
  "template": "women",
  "version": 3,
  "primary": ["bust", "waist", "hip"],
  "sizes": [
    {
      "label": "S",
      "ranges": {
        "bust": { "min_cm": 82, "max_cm": 88 },
        "waist": { "min_cm": 64, "max_cm": 70 },
        "hip": { "min_cm": 90, "max_cm": 96 }
      }
    },
    { "label": "M", "ranges": { "...": "..." } }
  ]
}
```

### 2.1 Fields

| Field              | Rule                                                                                                                                 |
| ------------------ | ------------------------------------------------------------------------------------------------------------------------------------ |
| `name`             | 1 to 60 characters, unique in the workspace                                                                                          |
| `template`         | `women` or `men`, the A-10 set (flows/vault.md §2); a chart is applied only to sessions of a client with the same template           |
| `primary`          | 1 to 4 measures of that template; they decide the size (§3). **[Default]** `bust, waist, hip` for women; `chest, waist, hip` for men |
| `sizes`            | 2 to 30 entries, ordered smallest to largest; the order is the size ladder                                                           |
| `sizes[].label`    | 1 to 12 characters, unique in the chart (`S`, `38`, `Size 12`); shown as written                                                     |
| `sizes[].ranges`   | measure name to `{min_cm, max_cm}`; only measures of the template (the 18 women's or 14 men's names), at least every primary one     |
| `min_cm`, `max_cm` | numbers from 10 to 200 with one decimal at most, `min_cm` below `max_cm`; always centimetres                                         |

Legacy and camera-pipeline names (`shoulder_width`, `hip_width`, `chest_girth`) are not chart measures: a chart names the
tape vocabulary only.

### 2.2 Validation (on save)

- `422 validation_failed` with the field path for any rule above.
- Every size lists every primary measure; a non-primary measure may be left out of a size (it is then skipped for that size).
- **Gaps and overlaps** between neighbouring sizes of a measure are warnings, not errors: the chart saves with a `warnings`
  list (`gap` with the two labels and the uncovered span in cm; `overlap` likewise) and the editor shows them. A gap makes a
  value in it unsized (§3.3); an overlap resolves to the smaller size (§3.1).
- Ranges must rise with the ladder: a size's `min_cm` for a measure may not be below the previous size's `min_cm` (`422`).

### 2.3 CSV import

One header row `label,<measure>_min,<measure>_max,...` in cm or, with a `unit=in` upload flag, inches; one row per size,
smallest first. Inches are converted at 2.54 cm and rounded to 0.1 cm (§4) once, on import; the chart is stored in cm.

## 3. Mapping rules

Inputs are the session's measurement values `v` (cm, rounded per §4) and the chart.

### 3.1 One measure to one size

For a measure `m` and the chart's sizes in ladder order, the **size of `m`** is the first size whose range for `m` satisfies
`min_cm <= v < max_cm`. The upper bound is exclusive so two neighbouring sizes can share a boundary (`88` belongs to the
next size up); the **top size's upper bound is inclusive**. An overlap therefore resolves to the smaller size; a size with
no range for `m` is skipped.

### 3.2 Many measures to one size

1. Take the primary measures that the session has a value for.
2. **Recommended size** is the **largest** of their sizes on the ladder (a garment is cut to fit the biggest of the
   measures; the smaller ones are taken in by the tailor). **[Default]**
3. `status` is:
   - `fit`: every present primary measure maps to the same size.
   - `between`: present primary measures map to different sizes, within one step of the ladder of each other. The export
     lists the per-measure sizes ("bust M, waist S, hip M").
   - `split`: two or more steps apart. The size is still the largest one and the export says "Consider separate sizes for
     top and bottom".
   - `below_chart` or `above_chart`: a primary value falls under the first size's lower bound or over the top size's upper
     bound. No size is recommended for that measure; with no size left the export says "Outside this chart" and offers made
     to measure. Values are never extrapolated.
   - `unsized`: a value sits in a gap between two sizes. Treated as `between` the two neighbours for the per-measure line,
     and the recommended size is the upper neighbour.
   - `incomplete`: no primary measure has a value, so there is nothing to map: "Not enough measurements".
4. A missing primary measure never blocks a size: the rule runs on those present, and the export lists the missing ones.
5. Non-primary measures are mapped (3.1) and listed per measure for the tailor; they do not change the recommended size.

### 3.3 Which session

The latest `complete` session of the client, or the session chosen in the export (flows/vault.md history). A shared
client's session counts only while the share is active. Sessions from photos and typed ones map the same way; a photo
session's `confidence` below the capture threshold (capture-qc.md) prints "Approximate" beside the size.

## 4. Rounding

- Stored values and chart bounds are cm. For comparison a value is **rounded to 0.1 cm, half away from zero**, then compared
  with the bounds, so `87.95` reads as `88.0` and the same input always lands in the same size. Rounding runs on the decimal value (the API's number as written), never on a binary float.
- Chart bounds are held at one decimal: inch imports convert at 2.54 and round once, half away from zero, to 0.1 cm.
- No interpolation and no size fractions: a size is one label from the chart.
- Display in an export follows the person's unit: centimetres to one decimal or inches to one decimal (`29.3 in`, as the
  client page shows it). The size label is the chart's own text, never reformatted.
- Locale: numbers follow the viewer's region, as every number in the product; the CSV always uses a dot and a comma
  separator regardless of locale so a spreadsheet reads it back.

## 5. Where it shows

| Place                   | What appears                                                                                                                                                        |
| ----------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| PDF export (F2-9)       | under the measurement table: chart name and version, the recommended size, the status line, and one row per mapped measure (value, size)                            |
| CSV export (F2-9)       | extra columns on every measure row: `size_chart`, `size_chart_version`, `measure_size`; and one summary row (`measure` = `_recommended`) with the size and `status` |
| Export sheet (web, app) | an optional Size Chart picker (None by default), listing the workspace's charts of the client's template, with a preview of the result before the file is made      |
| Anywhere else           | nowhere in v1 (§1)                                                                                                                                                  |

Exports carry the chart's `name` and `version` and an internal hash of the chart as used, so a chart edited later never
changes an export already made. The export record keeps those, not the values, under the same retention as the export
(data-model.md §4). Sizes derive from measurements, so they are as sensitive as the values: never logged, and deleted with
the export. A client who shares their measurements sees nothing of the designer's charts.

## 6. API

Additive to api.md §2 **[Default]**: `GET/POST /designer/size-charts`, `GET/PUT/DELETE /designer/size-charts/{id}` (a designer
only, `403 designer_profile_required`, another workspace's chart is `404`), and an optional `size_chart_id` on the export
request. A chart in use by an export can be edited (a new `version`) or deleted; old exports keep their snapshot.

## 7. Tests the build must carry

- A table of boundary cases for 3.1: a value equal to a lower bound, equal to an upper bound, in an overlap, in a gap, the
  top size's inclusive bound, below the first and above the last size.
- Rounding: `87.95`, `88.04`, `88.05`, an inch import of `34.5 in` (87.63 cm, so `87.6`), and a value that rounds across a
  bound.
- 3.2: `fit`, `between`, `split`, `incomplete`, a missing primary measure, a template mismatch (`409`), and the
  largest-wins rule against a hand-computed set.
- The same golden table in Go, web and Flutter if any client previews the result (the currency table's pattern,
  `check-currencies`).
- RLS: another designer cannot read, apply or delete a chart; an export made from a deleted chart still renders.

## 8. Open decisions

| Decision                                     | Default used above                                                                                     | Owner |
| -------------------------------------------- | ------------------------------------------------------------------------------------------------------ | ----- |
| Which measures decide the size               | women `bust, waist, hip`; men `chest, waist, hip`                                                      | owner |
| Largest-wins against separate top and bottom | largest wins, with a `split` note                                                                      | owner |
| A built-in chart set                         | none: every chart is supplied by the designer; a dataset of standard charts is an owner-supplied input | owner |
| A size shown outside exports                 | no                                                                                                     | owner |
