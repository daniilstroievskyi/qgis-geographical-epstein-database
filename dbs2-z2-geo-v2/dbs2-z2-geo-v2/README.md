# DBS2: spoločný offline dataset pre Z2, verzia 2

Verzia: `dbs2-z2-geo-v2`. Ide o doplnený vstup, nie hotové riešenie zadania.
Pôvodná v1 zostáva zachovaná. Priestorové dáta, udalosti, ostatné záznamy,
zdrojové dokumenty a mapové súbory sú nezmenené. Doplnili sme účastníkov už
zahrnutých udalostí, ich priradenia na osoby, kandidátov na priradenie a súvisiace osoby.

## Obnova do novej databázy

Potrebujete Python 3.10+, PostgreSQL 18 klienta/server, PostGIS 3.6 a
`postgis_raster`. V rozbalenom adresári spustite:

```sh
python3 verify.py
python3 restore.py --database dbs2_z2_v2
python3 verify.py --database dbs2_z2_v2
```

Ak už máte `dbs2_z2` z v1, nechajte ju nedotknutú a používajte novú
`dbs2_z2_v2`. Aj v QGIS a konfigurácii služby zmeňte názov databázy.
Skript odmietne existujúci cieľ. Na opakovanie zvoľte ďalší nový názov,
napríklad `dbs2_z2_v2_test`; automaticky nič nemaže a nepoužíva `--clean`.
Pri chybe uchová iba novo vytvorenú databázu na diagnostiku.
Vlastnú databázu Z1 nikdy neprepisujte; používa sa osobitne na P1.

Na Windows môže byť príkaz `python`. PG nástroje musia byť v PATH alebo v
adresári nastavenom cez `PG_BIN`. Pripojenie používa `PGHOST`, `PGPORT`,
`PGUSER` a `.pgpass`; heslá neodovzdávajte. Potrebujete právo vytvoriť databázu
a rozšírenia. Samotný import a dáta nevyžadujú internet, inštalátory/Docker image
sú osobitné. QGIS Server sa spúšťa lokálne pomocou Docker balíka z C2.

## Obsah a väzby

- Pôvodných 551 lokalít (537 s bodom), 8 849 geo väzieb a 2 031 udalostí.
- Pôvodné tabuľky finančných/vyšetrovacích záznamov a zdrojových dokumentov z C2.
- `graph.event_participants`: pôvodné mená a roly účastníkov zahrnutých udalostí.
- `graph.event_participant_person_map`: priradenia účastníkov na `graph.persons`,
  so zachovanými `match_method`, `match_confidence`, `is_primary` a poznámkou.
- `graph.event_participant_resolution_candidates`: osobitná tabuľka možných
  zhôd so `similarity_score`, poradím a poznámkou. Nie sú to potvrdené priradenia.
- `graph.persons`: iba osoby použité v priradeniach alebo kandidátoch týchto
  účastníkov, nie všetkých 1 614 osôb z pôvodnej databázy.
- Pôvodné `z2.regions`, `z2.routes`, `z2.dem`, `z2.layer_sources` a súbory v `assets/`.
- Importný dump, schéma, manifest, pevné parametre, pôvodné manifesty a SHA-256.

Reťazec je udalosť, jej účastník, priradenie a osoba. Cudzie kľúče sú validované.
Účastníci bez priradenia zostali zachovaní. Kandidáti sa nepresúvali do tabuľky
priradení. Pôvodné ID, roly, mená a skóre sme nezmenili. Presné počty sú v manifeste.

V `geo.entity_locations` sme **nevytvárali priame person väzby**. Účasť na
udalosti nepreukazuje fyzickú prítomnosť osoby na reprezentatívnom bode lokality.
Ani presná zhoda mena či skóre 1,00 nie sú dôkazom identity alebo účasti.
`match_confidence` označuje skóre priradenia mena; `geo.locations.confidence`
skóre priradenia lokality. Nepoužívajte ich zameniteľne; nie sú kalibrované pravdepodobnosti.

Q2/Q3 stále počítajú udalosti, transakcie a vyšetrovacie záznamy, nie osoby.
Po pripojení tabuľky účastníkov sa objekt môže zopakovať; nepridávajte takéto
spojenie do priestorových počtov bez správnej deduplikácie. Rozsah bodovaných úloh sa nemení.

## Parametre a neistota dát

Použite nezmenený `assignment-parameters.json` v2. Oproti v1 sa zmenilo iba
číslo snapshotu, nie analytické nastavenia ani checksumy mapových súborov.
Zdrojové geometrie sú EPSG:4326, X/Y = longitude/latitude, plochy EPSG:8857,
profil EPSG:32620. Anchor je 109, línia 1, polomery 25/100 km a odbery 250/1 000 m.

Raster je DSM Copernicus GLO-30 N18 W065, 144 dlaždíc 300 × 300 pixelov,
3 600 × 3 600 pixelov celkom, Float32, výšky v metroch EGM2008. Pôvodný TIFF
nemá deklarované NODATA, import rezervuje -9999, nula je platná. Pri bilinear
odbere zabezpečte susedné pixely aj cez hranice databázových dlaždíc.
Línia je učebný transekt, nie historická cestovná trasa. Regióny sú kartografické
de facto hranice Natural Earth, nie právny ani katastrálny podklad.

Geo zhody vznikli automaticky a neprešli úplným ručným sémantickým auditom.
S0/S1 používa confidence **lokality**, nie osoby. S1 zahŕňa všetky `resolved_*`
alebo `manual_override` z S0 s non-NULL confidence aspoň 0,80. Zdrojové vrstvy
tvoria vybraný snapshot, nie celý HF korpus. Plné vrstvy Z1 zostávajú vstupom P1.

Kontroly importu overujú aj hash každej tabuľky vrátane rasterových pixelov,
zachovanie pôvodného jadra, nové cudzie kľúče a rozsah doplnených vzťahov.
Spúšťajte ich pred meraniami, nie počas benchmarku. `schema.sql` je dokumentácia,
nespúšťajte ju navyše po obnove dumpu.

## Zdroje a licencie

Osoby a vzťahy pochádzajú z konzistentného read-only snapshotu lokálnej školskej
databázy. Obsah vybraných udalostí bol porovnaný s C2 hashom. Pôvodnú revíziu HF
sme pri tomto doplnení znova neoverovali; táto neistota je uvedená v manifeste.

Natural Earth 5.1.1 admin-0, public domain:
https://www.naturalearthdata.com/downloads/10m-cultural-vectors/10m-admin-0-countries/
https://www.naturalearthdata.com/about/terms-of-use/
Pôvodný ZIP a `geom_raw` sú zachované; oprava Egypta je uvedená v `repair_method`.

Copernicus GLO-30, distribúcia AWS, release 2021:
https://registry.opendata.aws/copernicus-dem/
https://copernicus-dem-30m.s3.amazonaws.com/readme.html
Úplná licencia je v `licenses/Copernicus-GLO30-license.pdf`.

© DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018 provided under COPERNICUS by the European Union and ESA; all rights reserved.

Organizácie zodpovedné za program Copernicus nenesú zodpovednosť za použitie dát.
Pri ďalšom šírení a úpravách rešpektujte úplnú licenciu. Učebný transekt je
prácou tímu DBS2, CC0-1.0. Pôvodné mapové súbory v2 sú byte-identické s v1.

## Bezpečnosť

Balík nie je anonymizovaný: obsahuje mená účastníkov aj texty dokumentov.
Zdieľajte ho iba schváleným kanálom predmetu, napríklad Teams. Neukladajte
korpus ani mená do verejného repozitára, verejnej AI či verejnej mapovej služby.
Licencie doplnených mapových dát neudeľujú nové práva k pôvodnému korpusu.
Názov, priradenie alebo geo väzba nie sú dôkazom správania konkrétnej osoby.
