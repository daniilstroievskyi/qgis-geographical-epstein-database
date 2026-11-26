# DBS2: lokalny QGIS Server

Balik pre cvicenie 4, checkpoint C2 a publikovanie v Z2. Kazdy student spusta
vlastny server. Image `dbs2/qgis-server:1.0` obsahuje QGIS Server **3.44.15**,
Nginx, Xvfb a nezavislu testovaciu mapu s troma syntetickymi bodmi.
Zakladny oficialny image je pripnuty SHA-256 digestom v `Dockerfile`.

Vlastny C2 vyber, jeho SQL, view a QGIS projekt vytvara student. Demo nie je
riesenie zadania. Povodny geo ZIP nemenime; jeho zmienku o serveri dodanom
vyucujucim nahradza tento lokalny Docker balik.

## 1. Pred cvicenim

Nainstalujte a spustite Docker Desktop s podporou Linux kontajnerov
(alebo Docker Engine + Compose na Linuxe). Na tvorbu projektu potrebujete aj
QGIS Desktop; odporucana je rovnaka vetva **3.44** ako na serveri.
Pred cvicenim stiahnite/nacitajte image a overte demo. Compose obmedzuje QGIS
na 2 CPU a 2 GB RAM; pocitajte aj s pamatou pre Desktop a pripadny PostGIS.

Image je **linux/amd64**. Na Intel/AMD bezi nativne, na Apple Silicon cez
emulaciu Docker Desktop. Na tomto Macu bol server otestovany cez Rosetta.
Nejde o nativny ARM image; Docker Desktop musi mat povolenu emulaciu x86.

## 2. Rychly start samotneho servera

Otvorte terminal v rozbalenom adresari tohto balika. Ak mate pripraveny offline
image od vyucujuceho, staci:

```sh
docker load -i dbs2-qgis-server-1.0-amd64.tar.gz
docker compose up -d --no-build --pull never
docker compose ps
```

Image archiv moze byt v inom adresari: upravte cestu pri `docker load`.
Alternativa zo zdrojov s internetom:

```sh
docker compose up -d --build
```

Server pocuva iba na **http://localhost:8080**. Testovacie capabilities:

```text
http://localhost:8080/demo/?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetCapabilities
```

Overenie WMS, WFS, PNG mapy a troch testovacich objektov:

```sh
docker compose exec -T qgis /usr/bin/python3 /opt/dbs2/check_server.py --expected-count 3
```

`healthy` znamena funkcny demo WMS/WFS, nie automaticky hotovy studentsky projekt
alebo spravne pripojenie k PostGIS. Cesta `/healthz` kontroluje len HTTP frontend.

## 3. Vyberte pripojenie k databaze

### A. Vas existujuci lokalny PostgreSQL

Pouzite samostatnu databazu `dbs2_c2` obnovenu podla geo balika. Vytvorte lokalny
subor `.env` podla `.env.example` a nastavte `DB_USER` na svoj databazovy login
a `DB_PASSWORD` na jeho heslo, ak ho server vyzaduje. Docker pripojenie pouziva
TCP; prihlasenie cez lokalny Unix socket nezarucuje pristup z kontajnera.
Na Postgres.app moze byt potrebne potvrdit pristup noveho klienta alebo nastavit
samostatny login s heslom. Zmeny pristupu robte vo vlastnej konfiguracii vedome.

V `config/pg_service.conf` nastavte skutocny port a databazu. Z kontajnera je host
`host.docker.internal`, **nie localhost**. Na Docker Engine/Linux musi PostgreSQL
pocuvat aj na adrese dostupnej z Docker bridge a `pg_hba.conf` povolit presne tento
zdroj, databazu a login; nepovolujte globalne `trust` pre vsetky adresy.

Po zmene `.env` kontajner vytvorte znovu:

```sh
docker compose up -d --no-build --force-recreate
```

### B. Samostatny PostGIS v Dockeri (jednotne C2 prostredie)

Tato alternativa nepotrebuje menit vas PostgreSQL pre Z1. V `.env` nastavte
`DB_USER=dbs2_c2` a vlastne `DB_PASSWORD`. Pri prvom pouziti treba internet pre
pripnuty PostGIS image, alebo ho vyucujuci poskytne offline.

```sh
docker compose -f compose.yaml -f compose.postgis.yaml up -d --no-build
```

PostGIS je dostupny z Desktopu ako `localhost:55432`, databaza `dbs2_c2`.
Z QGIS kontajnera sa cita cez host `postgres:5432`. Compose pouzije spravny
service subor automaticky. Nove prostredie ma prazdnu DB s PostGIS rozsirenim.

Overte geo ZIP pomocou jeho `verify.py`. Potom obnovte `data.dump` do tejto
prazdnej DB; prikazy fungujú aj bez shelloveho presmerovania na Windows:

```sh
docker compose -f compose.yaml -f compose.postgis.yaml cp /cesta/k/data.dump postgres:/tmp/c2.dump
docker compose -f compose.yaml -f compose.postgis.yaml exec -T postgres sh -c 'pg_restore --exit-on-error --single-transaction --no-owner --no-privileges -U "$POSTGRES_USER" -d dbs2_c2 /tmp/c2.dump'
docker compose -f compose.yaml -f compose.postgis.yaml exec -T postgres sh -c 'psql -U "$POSTGRES_USER" -d dbs2_c2 -c ANALYZE'
```

Do uz obnovenej DB nespustajte import druhykrat. Chyby obnovy neriesime automatickym
mazanim dat. `docker compose down` DB volume zachova; nepouzivajte `down -v`, ak
chcete zachovat svoju pracu. Zmena hesla v `.env` nemení heslo uz inicializovanej DB.
Pri tejto alternative pouzivajte oba Compose subory aj pri dalsich prikazoch.
Ak ste na cviceni 3 pracovali v inej DB, v tejto novej kopii znovu spustite svoje
SQL kontroly, index a view. SQL aj WFS potom porovnavajte proti tejto rovnakej DB.

## 4. Vlastny QGIS projekt a prenos pripojenia

1. V DB pripravte vlastne view `c2.locations_in_area` pre S0 podla C2.
2. V QGIS Desktop vytvorte PostgreSQL pripojenie so **Service = dbs2_c2**.
   Sablona `config/pg_service.desktop.conf.example` patri do vasho libpq service
   suboru. Pri alternative B zmente jeho port z 5432 na 55432. Cestu k suboru
   mozete urcit premennou `PGSERVICEFILE` pri spustani Desktopu.
3. Pri service pripojeni nechajte Host, Port a Database v dialogu prazdne,
   aby neprepisovali nastavenia zo service suboru. Zadajte rovnake pouzivatelske
   meno ako `DB_USER`. Heslo nezapisujte do projektu; Desktop ho moze pytat
   interaktivne. Server dostane heslo cez lokalne `.env`.
4. Pridajte view, zvolte `location_id` ako kluc a overte geometriu EPSG:4326.
   Pozor: view nema automaticky deklarovany primarny kluc. Unikatnost ID musite overit.
5. Nastavte kratky nazov vrstvy **locations_in_area**. V Project Properties ->
   QGIS Server -> WFS publikujte tuto vrstvu. Insert/Update/Delete nepovolujte.
6. Ulozte projekt bez hesiel ako **projects/mapa.qgz**. Nepouzivajte iba Desktop
   `authcfg` odkaz: jeho lokalna autentifikacna databaza nie je v kontajneri.
7. Overte `/ows/` WMS a WFS pomocou `requests.http`. Po zmene projektu mozte
   pouzit `docker compose restart qgis`, aby ste vylucili stary nacitany projekt.

Service nazov zostava rovnaky v projekte, ale host je na Desktope `localhost`
a na serveri `host.docker.internal` alebo `postgres`. Tato oddelena konfiguracia
riesi odlisnu sietovu adresu bez zapisovania hesla alebo hostitelskej cesty do image.
Pri starte sa spojenie a lokalne heslo zapisu do runtime service suboru pristupneho
iba QGIS procesu. Tento subor sa nevklada do image ani distribucneho ZIP.
Ak pouzijete ine priestorove subory v Z2, ulozte ich do `data/`; server ich vidi
ako `/data/`. Cesty musia existovat aj v kontajneri.

## 5. Overenie vlastneho projektu

```sh
docker compose exec -T qgis /usr/bin/python3 /opt/dbs2/check_server.py --base-url http://127.0.0.1/ows/ --layer locations_in_area --expected-count 53
```

Tento helper vypise hash ID rovnako ako C2. `--expected-hash` moze porovnat
vas SQL hash. Bez `maxFeatures` nacita jednu kompletnu WFS odpoved tohto maleho
projektu; ak vo vlastnom nastaveni zavediete limity/strankovanie, musite nacitat
vsetky stranky a overit uplnost samostatne. Samotnych 53 riadkov zhodu ID nedokazuje.

Volitelne spustite `python3 check_server.py --base-url http://localhost:8080/ows/
--layer locations_in_area --expected-count 53 --output results` na svojom pocitaci
(v jednom prikaze). Vysledky potom zostanu lokalne v `results/`.

WMS priklad ma verziu **1.3.0** a `EPSG:4326`: BBOX sa zapisuje v poradi
**latitude,longitude**, teda `39,-75,42,-72`. Rozsah pre SQL ma suradnice
`minX,minY,maxX,maxY = -75,39,-72,42`. WFS priklad nefiltruje bbox znovu,
pretoze publikuje uz presny S0 vyber vo view.

Nginx v tomto baliku nema zapnutu mapovu/dlazdicovu cache a odpovede maju
`Cache-Control: no-store`. QGIS stale moze cacheovat projekty/capabilities,
PostgreSQL stranky a OS subory. Dva rozdielne casy preto nepovazujte za dokaz
konkretnej cache ani za vykonovy benchmark.

## 6. Diagnostika a vypnutie

```sh
docker compose logs --tail 80 qgis
docker compose ps
docker compose down
```

- Port obsadeny: nastavte `HTTP_PORT=18080` v `.env` a vytvorte kontajner znovu.
- Demo funguje, `/ows/` nefunguje: skontrolujte `projects/mapa.qgz`, PostGIS login,
  service nazov, prava SELECT na view a publikovanie WFS v projekte.
- HTTP 200 s XML chybou nie je uspech. Kontrolujte obsah odpovede.
- Chyba PostGIS spojenia: socket login a Docker TCP login su dve odlisne cesty.
  Pri nejasnej konfiguracii pouzite izolovanu alternativu B.
- Chyba `exec format` na ARM: zapnite podporu emulacie `linux/amd64` v Dockeri.

Publikujte iba pozadovane geo atributy. `.env`, hesla, dump a zdrojove texty
nepatria do odovzdavaneho projektu ani image. Server sa nevystavuje do internetu.

## Zdroje

- [Oficialny QGIS Server Docker image](https://github.com/qgis/qgis-docker/tree/main/server)
- [QGIS Server konfiguracia](https://docs.qgis.org/3.44/en/docs/server_manual/config.html)
- [WMS GetMap a poradie osi](https://docs.qgis.org/3.44/en/docs/server_manual/services/wms.html)
- [Docker Desktop: pripojenie z kontajnera k hostovi](https://docs.docker.com/desktop/features/networking/)
- [PostgreSQL service subory](https://www.postgresql.org/docs/18/libpq-pgservice.html)
