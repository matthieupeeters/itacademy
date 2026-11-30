-- Fictitious demo data in the shape of the NKR event data: episodes (tumours) with events
-- (gebeurtenissen), the details registered for each event and their outcomes (uitkomsten).
-- Codes resemble NKR codes, but all data is generated: no real registry data.
-- v_gebeurtenis_detail flattens it into the relation that config/demo.json points the browser at.

CREATE TABLE tumorsoort (
    tumorsoort_id INTEGER PRIMARY KEY,
    hoofdgroep    TEXT NOT NULL,
    subgroep_code TEXT NOT NULL,
    subgroep_oms  TEXT NOT NULL,
    code          TEXT NOT NULL,
    oms           TEXT NOT NULL
);

INSERT INTO tumorsoort VALUES
    (1,  'Hoofd en hals', 'HH1', 'Mondholte',                       '101100', 'Tong'),
    (2,  'Hoofd en hals', 'HH1', 'Mondholte',                       '101200', 'Mondbodem'),
    (3,  'Hoofd en hals', 'HH2', 'Larynx',                          '102100', 'Glottis'),
    (4,  'Hoofd en hals', 'HH2', 'Larynx',                          '102200', 'Supraglottis'),
    (5,  'Hoofd en hals', 'HH3', 'Orofarynx',                       '103100', 'Tonsil'),
    (6,  'Hoofd en hals', 'HH3', 'Orofarynx',                       '103200', 'Tongbasis'),
    (7,  'Long',          'LO1', 'Niet-kleincellig longcarcinoom',  '301100', 'Adenocarcinoom long'),
    (8,  'Long',          'LO1', 'Niet-kleincellig longcarcinoom',  '301200', 'Plaveiselcelcarcinoom long'),
    (9,  'Long',          'LO2', 'Kleincellig longcarcinoom',       '302100', 'Kleincellig longcarcinoom'),
    (10, 'Borst',         'BR1', 'Invasief mammacarcinoom',         '501100', 'Ductaal mammacarcinoom'),
    (11, 'Borst',         'BR1', 'Invasief mammacarcinoom',         '501200', 'Lobulair mammacarcinoom'),
    (12, 'Borst',         'BR2', 'Mammacarcinoom in situ',          '502100', 'DCIS');

CREATE TABLE episode (
    episode_id     INTEGER PRIMARY KEY,
    tumorsoort_id  INTEGER NOT NULL REFERENCES tumorsoort (tumorsoort_id),
    soort_episode  TEXT NOT NULL,
    incidentiejaar INTEGER NOT NULL,
    geslacht       TEXT NOT NULL
);

WITH RECURSIVE n (i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 4000)
INSERT INTO episode
SELECT i,
    1 + (i * 7) % 12,
    CASE WHEN i % 9 = 0 THEN 'REC' ELSE 'DIA' END,
    2018 + (i * 5) % 6,
    CASE WHEN 1 + (i * 7) % 12 >= 10 OR i % 3 = 0 THEN 'V' ELSE 'M' END
FROM n;

-- kans: per mille of the episodes (of the tumour group, when hoofdgroep is set) with this event.
CREATE TABLE gebeurtenis (
    gebeurtenis_id INTEGER PRIMARY KEY,
    code           TEXT NOT NULL,
    oms            TEXT NOT NULL,
    type           TEXT NOT NULL,
    hoofdgroep     TEXT,
    kans           INTEGER NOT NULL
);

INSERT INTO gebeurtenis VALUES
    (1,  'DG01',   'Pathologische bevestiging',        'Uitslag',     NULL,            990),
    (2,  'DG02',   'Patientgesprek',                   'Uitslag',     NULL,            950),
    (3,  '8120',   'Schildwachtklierprocedure',        'Uitslag',     'Borst',         700),
    (4,  'HH07',   'Behandelplan HH team',             'Uitslag',     'Hoofd en hals', 980),
    (5,  '000000', 'Geen behandeling',                 'Behandeling', NULL,            100),
    (6,  '000001', 'Active surveillance',              'Behandeling', NULL,             30),
    (7,  '120000', 'Lokale tumorresectie',             'Behandeling', NULL,            550),
    (8,  '300000', 'Radiotherapie',                    'Behandeling', NULL,            450),
    (9,  '400000', 'Chemotherapie',                    'Behandeling', NULL,            350),
    (10, 'HHC01',  'Postoperatieve complicatie',       'Complicatie', 'Hoofd en hals', 120),
    (11, 'LOC01',  'Postoperatieve complicatie long',  'Complicatie', 'Long',           90);

CREATE TABLE detail (
    detail_id INTEGER PRIMARY KEY,
    code      TEXT NOT NULL,
    oms       TEXT NOT NULL
);

-- 99D8 has no description on purpose: the real data has such labels too ("99D8 -").
INSERT INTO detail VALUES
    (1,  '99D41', 'Morfologie'),
    (2,  '99D42', 'Tumorgedrag'),
    (3,  '99D43', 'Differentiatiegraad'),
    (4,  '99D30', 'Rookstatus'),
    (5,  '99D31', 'Alcoholgebruik'),
    (6,  '99D3',  'Performance status'),
    (7,  '99D15', 'Uitslag schildwachtklier'),
    (8,  '99D19', 'Aantal verwijderde schildwachtklieren'),
    (9,  'HHD08', 'ACE-27 score'),
    (10, '99D17', 'Reden geen behandeling'),
    (11, '18D10', 'Radicaliteit'),
    (12, '99D56', 'Chirurgische techniek'),
    (13, '18D27', 'Categorie marge'),
    (14, '99D18', 'Totale dosis (Gy)'),
    (15, '99D20', 'Aantal fracties'),
    (16, '99D16', 'Aantal kuren'),
    (17, 'HHD82', 'Nabloeding'),
    (18, 'HHD84', 'Wondinfectie'),
    (19, 'LOD01', 'Luchtlekkage'),
    (20, '99D8',  '');

-- Which details an event can have, in which incidence years, and for which per mille of the events.
CREATE TABLE gebeurtenis_detail (
    gebeurtenis_id INTEGER NOT NULL REFERENCES gebeurtenis (gebeurtenis_id),
    detail_id      INTEGER NOT NULL REFERENCES detail (detail_id),
    kans           INTEGER NOT NULL,
    vanaf_jaar     INTEGER,
    tot_jaar       INTEGER,
    PRIMARY KEY (gebeurtenis_id, detail_id)
);

INSERT INTO gebeurtenis_detail VALUES
    (1, 1, 1000, NULL, NULL), (1, 2, 1000, NULL, NULL), (1, 3, 950, NULL, NULL), (1, 20, 150, NULL, 2019),
    (2, 4, 980, NULL, NULL), (2, 5, 980, NULL, 2021), (2, 6, 900, NULL, NULL),
    (3, 7, 1000, NULL, NULL), (3, 8, 1000, NULL, NULL),
    (4, 9, 990, NULL, NULL),
    (5, 10, 950, NULL, NULL),
    (7, 11, 980, NULL, NULL), (7, 12, 900, NULL, NULL), (7, 13, 700, 2020, NULL),
    (8, 14, 1000, NULL, NULL), (8, 15, 1000, NULL, NULL),
    (9, 16, 800, NULL, NULL),
    (10, 17, 400, NULL, NULL), (10, 18, 600, NULL, NULL),
    (11, 19, 1000, NULL, NULL);

-- Coded outcomes; volgnr 0 is the most frequent. Details without rows here (doses, counts) have no outcome.
CREATE TABLE uitkomst (
    uitkomst_id INTEGER PRIMARY KEY,
    detail_id   INTEGER NOT NULL REFERENCES detail (detail_id),
    volgnr      INTEGER NOT NULL,
    code        TEXT NOT NULL,
    oms         TEXT NOT NULL
);

INSERT INTO uitkomst (detail_id, volgnr, code, oms) VALUES
    (1, 0, '8070/3', 'Plaveiselcelcarcinoom NNO'), (1, 1, '8140/3', 'Adenocarcinoom NNO'),
    (1, 2, '8500/3', 'Ductaal carcinoom'), (1, 3, '8041/3', 'Kleincellig carcinoom'),
    (2, 0, '3', 'Maligne, primaire lokalisatie'), (2, 1, '2', 'In situ'),
    (3, 0, '9', 'onbekend/n.v.t./niet bepaald'), (3, 1, '2', 'graad II: matig gedifferentieerd/intermediair'),
    (3, 2, '1', 'graad I: goed, hoog gedifferentieerd/laaggradig'),
    (3, 3, '3', 'graad III: slecht (weinig) gedifferentieerd/hooggradig'), (3, 4, '4', 'graad IV: ongedifferentieerd/anaplastisch'),
    (4, 0, '2', 'Voormalig roker'), (4, 1, '1', 'Nooit gerookt'), (4, 2, '3', 'Huidige roker'), (4, 3, '9', 'Onbekend'),
    (5, 0, '1', 'Geen'), (5, 1, '2', 'Matig'), (5, 2, '3', 'Overmatig'), (5, 3, '9', 'Onbekend'),
    (6, 0, '1', 'WHO 1'), (6, 1, '0', 'WHO 0'), (6, 2, '2', 'WHO 2'), (6, 3, '3', 'WHO 3'), (6, 4, '4', 'WHO 4'),
    (7, 0, '0', 'Negatief'), (7, 1, '1', 'Positief'), (7, 2, '9', 'Niet gevonden'),
    (9, 0, '1', 'Mild'), (9, 1, '0', 'Geen'), (9, 2, '2', 'Matig'), (9, 3, '3', 'Ernstig'),
    (10, 0, '2', 'Comorbiditeit'), (10, 1, '1', 'Wens patient'), (10, 2, '3', 'Slechte conditie'), (10, 3, '9', 'Onbekend'),
    (11, 0, 'R0', 'Radicaal'), (11, 1, 'R1', 'Microscopisch irradicaal'), (11, 2, 'R2', 'Macroscopisch irradicaal'),
    (11, 3, 'RX', 'Onbekend'),
    (12, 0, '1', 'Open'), (12, 1, '2', 'Endoscopisch'), (12, 2, '3', 'Robotgeassisteerd'),
    (13, 0, '1', 'Vrij (> 5 mm)'), (13, 1, '2', 'Krap (1-5 mm)'), (13, 2, '3', 'Niet vrij (< 1 mm)'),
    (17, 0, '0', 'Nee'), (17, 1, '1', 'Ja'),
    (18, 0, '0', 'Nee'), (18, 1, '1', 'Ja'),
    (19, 0, '0', 'Nee'), (19, 1, '1', 'Ja');

-- One row per episode, event and detail. Events without a detail get one row with detail_id NULL.
CREATE TABLE feit_gebeurtenis_detail (
    episode_id     INTEGER NOT NULL REFERENCES episode (episode_id),
    gebeurtenis_id INTEGER NOT NULL REFERENCES gebeurtenis (gebeurtenis_id),
    detail_id      INTEGER REFERENCES detail (detail_id),
    uitkomst_id    INTEGER REFERENCES uitkomst (uitkomst_id)
);

-- Deterministic pseudo-random choices: hashes of the ids instead of random(), so every database
-- built from this migration holds the same data.
WITH eg AS (
    SELECT e.episode_id, e.incidentiejaar, g.gebeurtenis_id
    FROM episode e
    JOIN tumorsoort t ON t.tumorsoort_id = e.tumorsoort_id
    JOIN gebeurtenis g ON g.hoofdgroep IS NULL OR g.hoofdgroep = t.hoofdgroep
    WHERE (e.episode_id * 2654435761 + g.gebeurtenis_id * 40503) % 1000 < g.kans
),
egd AS (
    SELECT eg.episode_id, eg.gebeurtenis_id, gd.detail_id,
        (eg.episode_id * 1103515245 + COALESCE(gd.detail_id, 0) * 12345) % 100 AS h
    FROM eg
    LEFT JOIN gebeurtenis_detail gd
        ON gd.gebeurtenis_id = eg.gebeurtenis_id
        AND eg.incidentiejaar BETWEEN COALESCE(gd.vanaf_jaar, 0) AND COALESCE(gd.tot_jaar, 9999)
        AND (eg.episode_id * 69069 + gd.detail_id * 9973 + eg.gebeurtenis_id * 7) % 1000 < gd.kans
)
INSERT INTO feit_gebeurtenis_detail
SELECT episode_id, gebeurtenis_id, detail_id,
    (SELECT u.uitkomst_id FROM uitkomst u
     WHERE u.detail_id = egd.detail_id
       AND u.volgnr = h * h * (SELECT COUNT(*) FROM uitkomst c WHERE c.detail_id = egd.detail_id) / 10000)
FROM egd;

CREATE VIEW v_gebeurtenis_detail AS
SELECT f.episode_id,
    t.hoofdgroep                           AS tumorsoort_hoofdgroep,
    t.subgroep_code || ' - ' || t.subgroep_oms AS tumorsoort_subgroep,
    t.code || ' - ' || t.oms               AS tumorsoort,
    e.soort_episode,
    e.incidentiejaar,
    e.geslacht,
    g.type                                 AS gebeurtenis_type,
    g.code || ' - ' || g.oms               AS gebeurtenis,
    rtrim(d.code || ' - ' || d.oms)        AS detail,
    u.code || ' - ' || u.oms               AS uitkomst
FROM feit_gebeurtenis_detail f
JOIN episode e     ON e.episode_id = f.episode_id
JOIN tumorsoort t  ON t.tumorsoort_id = e.tumorsoort_id
JOIN gebeurtenis g ON g.gebeurtenis_id = f.gebeurtenis_id
LEFT JOIN detail d   ON d.detail_id = f.detail_id
LEFT JOIN uitkomst u ON u.uitkomst_id = f.uitkomst_id;
