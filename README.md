# 📚 hAI.Bookz

<p align="center"><img src="bibli_i.png" alt="hAI.Bookz Logo" width="220"></p>

![Docker](https://img.shields.io/badge/Docker-Portainer--Stack-2496ED?logo=docker&logoColor=white)
![Upstream](https://img.shields.io/badge/Upstream-mybibli-8A2BE2)
![Lizenz](https://img.shields.io/badge/Lizenz-AGPL--3.0-blue)
![Secret-Scan](https://github.com/jbkunama1/hAI.Bookz/actions/workflows/secret-scan.yml/badge.svg)

Katalog für die eigene Bibliothek aus gedruckten Büchern. Der Stack nutzt das fertige Image von
[mybibli](https://github.com/guycorbaz/mybibli) (Docker Hub `gcorbaz/mybibli`) – kein Fork, kein eigener Build.

> hAI.Bookz ist nicht mit dem mybibli-Projekt affiliiert.

## ✨ Funktionen (laut Upstream)

- 🔎 Bücher per ISBN/EAN nachschlagen – Tastatur, USB-Scanner oder Handykamera (Kamera braucht HTTPS)
- 🌍 Metadaten von BnF, Google Books, Library of Congress, Open Library, K10plus
- 🗂️ Regale, Standorte, Verleih, Wunschliste
- 🔑 API-Schlüssel und MCP-Endpunkt `/api/mcp` für automatisches Eintragen
- 🇩🇪 Oberfläche auch auf Deutsch

## 🧱 Aufbau

| Dienst | Image | Netz | Daten |
|---|---|---|---|
| `app` | `gcorbaz/mybibli` | `highfishNetwork` | `/opt/hai-bookz/{covers,logs,backups}` |
| `init` | `busybox:1.37` | kein Netz | setzt einmalig Besitzer 1000 für `covers`, `logs`, `backups` |
| `db` | `mariadb:10.11` | `highfishNetwork` (kein Host-Port) | `/opt/hai-bookz/db` |

Port: `HOST_PORT` (Standard 8007) → Container 8080. Healthcheck auf `/health`.

## 🚀 Installation

```bash
# optional – der Dienst `init` erledigt das beim Start automatisch
sudo mkdir -p /opt/hai-bookz/{covers,logs,backups,db}
sudo chown -R 1000:1000 /opt/hai-bookz/{covers,logs,backups}
sudo chmod 700 /opt/hai-bookz/backups
```

In Portainer: **Stacks → Add stack → Repository** `https://github.com/jbkunama1/hAI.Bookz`,
Compose-Pfad `docker-compose.yml`, Variablen aus `.env.example` setzen (Passwörter verdeckt).
Danach `http://localhost:8007` öffnen und den Einrichtungsassistenten durchlaufen.

## 🔒 Härtung

UID 1000, read-only Root-Dateisystem, alle Capabilities entfernt, `no-new-privileges`, Speicherlimit 512 MB, Datenbank ohne veröffentlichten Port, erreichbar über den eindeutigen Namen `hai-bookz-db`.
