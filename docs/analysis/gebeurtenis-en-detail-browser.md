# Analysis: "Gebeurtenis en detail browser" (Excel)

Analysis of the Excel workbook `Gebeurtenis en detail browser.xlsx`, as a starting point for rebuilding its functionality in SQLPage.

Internal server names, personal names and the patient counts in the workbook are deliberately left out: this repository is public.

## Purpose

The workbook's own explanation (sheet "Uitleg van de browser"):

> Deze draaitabel is gemaakt om te verkennen welke gebeurtenissen / gebeurtenisdetails / gebeurtenisuitkomsten voorkomen in de NKR data in het DWH. Het is dus vooral een verkenningstool dan een analysetool.

So it is a **discovery tool, not an analysis tool**. For a selection of tumours (tumour type, episode type, incidence year) it answers:

- which *events* (gebeurtenissen: treatments, complications, results) are registered,
- which *details* (gebeurtenisdetails: data items such as "99D43 - Differentiatiegraad") are filled in for those events,
- which *outcomes* (gebeurtenisuitkomsten: the coded values of a detail) occur,

and for each of these, **in how many episodes** it occurs, absolutely and as a percentage of all episodes in the selection.

Typical users are researchers who want to know which data items the Netherlands Cancer Registry (NKR) holds for a tumour group, and how complete they are, before requesting a research data set.

## Technical structure

| Part | Contents |
|---|---|
| Sheet "Gebeurtenis en detail" | One pivot table (`Draaitabel1`), no formulas. |
| Sheet "Uitleg van de browser" | Explanation text plus 11 screenshots showing five example configurations. |
| Data source | An OLAP connection (provider `MSOLAP.8`, SQL Server Analysis Services) to cube/perspective `NKRExplore`, catalog `DWH_zonder_nkronline`. An older second connection points to catalog `DWH`. Windows authentication (SSPI). |
| Refresh | `refreshOnLoad="1"`, `saveData="0"`: the pivot is re-queried each time the file is opened. Without access to the cube the file shows nothing useful. |
| Macros / VBA | None. |

Access restrictions mentioned in the workbook:

- it only works inside Citrix;
- it only works for users in a group with access to the DWH cube.

### Measure

There is a single measure, **`[Measures].[AantalEpisodes]`**, the number of **distinct episodes**. This matters for any reimplementation:

- It is a **distinct count**, not additive. The grand total ("Eindtotaal") is the number of distinct episodes in the whole selection, *not* the sum of the rows. One episode has many events and details, so the row values add up to much more than the total.
- The "% van eindtotaal" / "% van groep" column in the screenshots is `row count / grand total`: the share of episodes in the selection where that event/detail/outcome is present. These percentages also don't add up to 100% (except in the outcome view, where each episode has one value per detail).

### Dimensions used

Fields used in the saved layout and the example configurations:

| Role | Cube hierarchy | Example values |
|---|---|---|
| Filter | `DimTumorsoort.DefaultTumorsoortHoofdgroepOmschrijving` | Hoofd en hals |
| Filter | `DimTumorsoort.DefaultTumorsoortSubgroepCodeOms` | All |
| Filter | `DimTumorsoort.TumorsoortCodeOms` | All |
| Filter | `DimSoortEpisode.SoortEpisodeCode` | DIA |
| Filter / row | `DimIncidentieDatum.IncidentieJaar` | 2018, 2021 |
| Row | `DimGebeurtenis.GebeurtenisTypeOmschrijving` (shown as "Type") | Behandeling, Complicatie, Uitslag |
| Row / filter | `DimGebeurtenis.GebeurtenisCodeOms` | 000000 - Geen behandeling, 120000 - Lokale tumorresectie, HH04 - 1e PA bevestiging |
| Row / filter | `DimGebeurtenisDetail.GebeurtenisDetailCodeOms` | 18D10 - Radicaliteit, 99D43 - Differentiatiegraad |
| Row | `DimGebeurtenisDetail.GebeurtenisUitkomstCodeOms` | 2 - graad II: matig gedifferentieerd/intermediair |

The `*CodeOms` attributes are "code - description" labels. Each concept has separate `Code`, `Omschrijving` and `CodeOms` attributes.

Other dimensions in the cube's field list, available to users but not used in the examples:

- `DimGeaggregeerdStadium` (stage)
- `DimGebeurtenisRegistratieStatus`
- `DimGedrag`
- `DimGeslacht`
- `DimIncidentieLeeftijd` (age, age categories)
- `DimMorfologie`
- `DimTopografieSublokalisatie`
- `DimDifferentiatiegraad`
- `DimBasisDiagnose`
- `DimComorbiditeit`
- `DimBehandelGroepChemo` / `Hormoon` / `Radio` / `Target`
- `DimEigenInstelling` / `DimDiagnoseAfgeleidInstelling` (hospital)
- dates: `DimDiagnoseDatum`, `DimBeginGebeurtenisDatum`, `DimDeadlineDatum`, plus the full year/quarter/month hierarchy of `DimIncidentieDatum`

Most dimensions also have `RecordNietVanToepassingIndicatie` / `RecordOnbekendIndicatie` attributes (not applicable / unknown flags).

### Implied data model

The event hierarchy **Type → Gebeurtenis → Detail → Uitkomst** is the core:

```
Episode (tumour)                 grain of the measure (distinct count)
 ├─ tumour type, episode type, incidence date, age, sex, stage, hospital, ...
 └─ Gebeurtenis (event)          type: Behandeling / Complicatie / Uitslag
     └─ Detail (data item)       e.g. 99D43 - Differentiatiegraad
         └─ Uitkomst (value)     e.g. 2 - graad II ...
```

The underlying fact is therefore at the grain **episode × event × detail (× outcome)**, and the measure is `COUNT(DISTINCT episode)` over that fact, filtered by the episode-level dimensions.

## Saved state of the workbook

- **Filters:** Hoofdgroep = *Hoofd en hals*, Subgroep = *All*, SoortEpisode = *DIA*, IncidentieJaar = *2021*.
- **Rows:** Type, GebeurtenisDetailCodeOms.
- **Values:** Aantal (AantalEpisodes) only; the "% van eindtotaal" column from the explanation is not in the saved layout.
- **Result:** about 120 detail rows over three types (Behandeling, Complicatie, Uitslag) plus a grand total.
- **Hidden selection:** the layout also stores a member selection on `GebeurtenisCodeOms` (two sentinel node procedure events, 8120/8122) although that field is not in the layout. It looks like a leftover from an earlier configuration.

## Usage scenarios (from the explanation sheet)

Each scenario is one pivot layout. Columns are always **Aantal** and **% van eindtotaal**.

| # | Question | Filters | Rows |
|---|---|---|---|
| 1 | Which **events** occur? | tumour group, subgroup, tumour type, episode type, year | Type, GebeurtenisCodeOms |
| 2 | Which **details** occur (for an event)? | as 1 + GebeurtenisCodeOms | Type, GebeurtenisDetailCodeOms |
| 3 | Which **outcomes** occur (for a detail)? | as 2 + GebeurtenisDetailCodeOms | Type, GebeurtenisUitkomstCodeOms |
| 4 | Which **event + detail combinations** occur? | as 1 | Type, GebeurtenisCodeOms, GebeurtenisDetailCodeOms |
| 5 | Which **details occur in which incidence year**? | as 1, without year | Type, GebeurtenisDetailCodeOms, IncidentieJaar |

Scenarios 1 → 2 → 3 form a **drill-down**: choose an event, then a detail of that event, then see the distribution of its values. Scenario 5 is a **trend/completeness view**: it shows, for example, when a data item started or stopped being registered (a detail present in 2015–2016 and almost absent from 2017).

How users work with it:

- drag fields between the filter and row areas of the PivotTable field list;
- use multi-select in filters (enabled on the tumour group field);
- expand and collapse row groups (outline layout with +/- buttons);
- press Escape to cancel a query that is too large.

## Observed data characteristics

These affect how a browser should display the data:

- **Empty outcomes:** an outcome is shown as `-` when a detail has no coded value.
- **Data quality:** some labels are incomplete, e.g. a detail shown as `99D8 -` next to `99D8 - Pathologische tumorgrootte (mm)`, so code and description must be shown separately or handled when missing.
- **Events without details:** some events have no details at all (e.g. `000001 - Active surveillance`); in scenario 4 they appear with an empty detail column.
- **Generic and tumour-specific details:** detail codes mix generic items (`99Dxx`), tumour-specific items (`HHDxx` for head and neck, `GYNDxx`, `NETDxx`), and lab values with units in the description (`77D11 - Hb (mmol/l)`).
- **Free-text values:** some details are free values (dates, doses, sizes in mm). Their outcome lists can be long; the explanation warns about this.

## Limitations of the Excel tool

These are the motivation for a web version:

- **Access:** only inside Citrix, with Excel, for users in the cube's access group.
- **Usability:** users must know how to use the PivotTable field list. The explanation spends most of its text on this.
- **Performance:** broad filters with several row fields produce huge result sets ("Let dus op de filtering"); there is no limit or paging.
- **Fragility:** the layout is not reproducible or shareable. Each user saves their own copy, and there is no link to a given selection.
- **No export:** there is no export of the selection, other than copying cells.

## Requirements for a SQLPage version

Derived from the above, in terms of the existing explorer on `main`:

1. **Filters:**
   - multi-select for tumour group, subgroup, tumour type, episode type and incidence year;
   - optional filters for event and detail, to drill down.
2. **View selection:**
   - a choice between the five scenarios (events / details / outcomes / event+detail / detail × year);
   - free row-field selection is not needed to cover the examples.
3. **Measure:**
   - `COUNT(DISTINCT episode)` per row, plus the grand total over the whole selection, computed separately and not as a sum of rows;
   - percentage = row / grand total.
4. **Hierarchical table:**
   - rows grouped by Type (and by event in scenario 4);
   - a table is more appropriate than a chart, since the tool is about listing what exists;
   - a chart fits scenario 5 (details × year as a heat map or lines).
5. **Drill-down links:**
   - clicking an event opens scenario 2 filtered on that event;
   - clicking a detail opens scenario 3 filtered on that detail;
   - this replaces the drag-and-drop of the Excel version.
6. **Shareable URLs and CSV download:** these come for free with the GET form and `format=csv` pattern of the existing explorer.
7. **Guarding against large results:** require at least a tumour group, or limit the number of rows and say so.
8. **Labels:** show code and description, and handle missing descriptions and empty outcomes (`-`).
9. **Data:** the real NKR cube is not reachable from this app. A demo data set in SQLite with the same shape is needed:
   - tables: episodes, tumour types, events, details, outcomes;
   - the fact table at the event × detail × outcome grain per episode;
   - fictitious data only.

## Implementation

The SQLPage version on this branch implements these requirements; see the [README](../../README.md). Two deviations from the list above:

- **Outcome view:** it also groups by detail, so outcomes of different details don't mix when several details are selected.
- **No chart:** there is no chart for the per-year view (yet).
