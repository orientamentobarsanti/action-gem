# 💎 Action Gem

App multipiattaforma in Flutter (Windows .exe portatile + Android) con layout adattivo per orchestrare repository GitHub senza clonarlo, lanciare GitHub Actions via workflow_dispatch, generare fix con AI tramite file descrittore e pushare modifiche (inclusi nuovi file) con commit atomico Git Data API.

<a id="indice"></a>

## 🧭 Indice

- [Panoramica e flusso operativo](#panoramica-e-flusso-operativo)
- [Download Diretti (Ultima Versione)](#download-diretti)
- [Funzionalità principali](#funzionalità-principali)
- [Architettura e layout adattivo](#architettura-e-layout-adattivo)
- [File descrittore: repo_map.json](#file-descrittore-repo_mapjson)
- [Sincronizza la Repo Map JSON](docs/sync-repo-map.md)
- [Configurazione API key e reset totale](#configurazione-api-key-e-reset-totale)
- [Routing AI, fallback e gestione errori](#routing-ai-fallback-e-gestione-errori)
- [Editor, bozze locali e commit singolo](#editor-bozze-commit)
- [GitHub Actions e push atomico](#github-actions-e-push-atomico)
- [Test, build, release e pacchettizzazione](#test-build-release-e-pacchettizzazione)
- [Risoluzione problemi comuni](#risoluzione-problemi-comuni)

---

<a id="panoramica-e-flusso-operativo"></a>

## 🚀 Panoramica e flusso operativo

`Action Gem` lavora direttamente sulle API REST e Git Data API di GitHub: non scarica l'intero storico o working tree in locale, riducendo tempi, spazio su disco e token consumati.

1. Impostazioni (SettingsPage): inserisci owner/repo GitHub, branch predefinito, percorso del descrittore (es. repo_map.json), PAT GitHub e API key AI.
2. Esplorazione (RepoExplorerView): carica branch, ultimi commit, albero ricorsivo, workflow .yml e repo_map.json.
3. Fix Chat (FixChatPanel): invia task + descrittore all'AI per individuare target_files e new_files, scarica da GitHub solo i file necessari e genera modifiche complete.
4. Revisione e Push (CommitReviewDrawer): ispeziona file modificati (MOD) e nuovi (NEW), seleziona cosa includere, modifica il messaggio di commit e spinge sul branch scelto.

[⬆️ Torna su](#indice)

---

<a id="download-diretti"></a>

## ⬇️ Download Diretti (Ultima Versione)

- **Download diretto ultimo eseguibile Windows RELEASE:** [Scarica action_gem-windows-portable.zip](https://github.com/orientamentobarsanti/action-gem/releases/download/last/action_gem-windows-portable-v0.1.0+1.zip)


Scansiona il QR Code dal tuo smartphone Android oppure utilizza il link diretto subito sotto:

![QR Code Download action_gem.apk RELEASE](https://api.qrserver.com/v1/create-qr-code/?size=200x200&data=https://github.com/orientamentobarsanti/action-gem/releases/download/last/action_gem-android-v0.1.0+1_.apk)

- **Download diretto ultimo APK Android RELEASE:** [Scarica action_gem-android.apk](https://github.com/orientamentobarsanti/action-gem/releases/download/last/action_gem-android-v0.1.0+1_.apk)


[⬆️ Torna all'indice](#indice)

---


<a id="funzionalità-principali"></a>

## ✨ Funzionalità principali

- Esplorazione repo senza clone: albero file ricorsivo (/git/trees), lista branch, ultimi commit e anteprima file on-demand.
- Lanciatore GitHub Actions: parsing automatico di workflow_dispatch (input testuali, obbligatori, default, opzioni) e avvio sul branch selezionato.
- Discovery guidata dal descrittore: l'AI usa la mappa del repository per scegliere solo i file pertinenti e proporre nuovi moduli.
- Gestione file nuovi e modificati: coda unificata con badge NEW / MOD, checkbox di inclusione e anteprima del contenuto.
- Errori parlanti tipizzati: mappatura centralizzata di HTTP, rete, JSON/YAML e storage in AppException con suggerimenti d'azione.

[⬆️ Torna su](#indice)

---

<a id="architettura-e-layout-adattivo"></a>

## 🧩 Architettura e layout adattivo

Il progetto adotta un'organizzazione feature-first con separazione pragmatica tra modelli, data layer e UI:

```text
.github/
└── workflows/
    └── build-release.yml
    └── sync-repo-map.yml
└── assets/
    └── icon/
        ├── action_gem_1024.png
        ├── action_gem_foreground.png
    └── templates/
        └── sync_repo_map/
            ├── enrich_repo_map.py
            ├── generate_repo_map.py
            ├── sync-repo-map.md
            ├── sync-repo-map.yml
└── docs/
    └── sync-repo-map.md   
lib/
├── main.dart
├── app.dart
├── core/
│   ├── config/model_catalog.dart
│   ├── errors/{app_exception.dart,error_mapper.dart}
│   ├── layout/adaptive_scaffold.dart
│   └── storage/secure_secrets_store.dart
|   └── theme/app_theme.dart
├── shared/
│   └── widgets/
│   │    ├── error_banner.dart
│   │    └── code_preview.dart
│   │    └── repo_file_editor.dart
|   └── utils/
│       ├── external_url_opener.dart
│       ├── external_url_opener_io.dart
│       ├── external_url_opener_stub.dart
│       ├── external_url_opener_web.dart
│       ├── file_downloader_io.dart
│       └── file_downloader_stub.dart
│       └── file_downloader_web.dart
│       └── file_downloader.dart
└── features/
    ├── settings/
    │   ├── models/app_settings.dart
    │   ├── data/settings_repository.dart
    │   └── presentation/settings_page.dart
    ├── editor/
    │   └── presentation/editor_page.dart
    ├── github_repo/
    │   ├── models/repo_models.dart
    │   ├── data/{github_api_client.dart,descriptor_parser.dart, sync_repo_map_bootstrap.dart}
    │   └── presentation/{repo_explorer_view.dart,workflow_runner_sheet.dart}
    ├── ai_orchestrator/
    │   ├── models/ai_fix_plan.dart
    │   └── data/{ai_provider_client.dart,ai_router_service.dart}
    ├── fix_chat/
    │   ├── models/chat_message.dart
    │   └── presentation/fix_chat_panel.dart
    └── commit_review/
        ├── models/pending_change.dart
        └── presentation/commit_review_drawer.dart
scripts/
└── enrich_repo_map.py
└── generate_repo_map.py
test/
├── code_integrity_test.dart
├── descriptor_parser_test.dart
├── error_mapper_test.dart
└── ai_router_service_test.dart
repo_map.json
repo_map_model.json
README.md
pubspec.yaml
```

- Desktop / schermi larghi (>= 900dp): NavigationRail laterale e viste affiancate (es. albero/commit + anteprima file, lista modifiche + preview).
- Android / schermi compatti: NavigationBar in basso, tab/sheet ottimizzati per il tocco e tastiera.

[⬆️ Torna su](#indice)

---

<a id="file-descrittore-repo_mapjson"></a>

## 🗺️ File descrittore: repo_map.json

Il file descrittore mappa i file del repository target alle loro responsabilità, funzionalità ed export così che Action Gem capisca dove intervenire senza leggere tutto il codice.

Come crearlo:
1. Parti dal modello di riferimento presente nel progetto: repo_map_model.json.
2. Duplicalo o rinominalo in repo_map.json (oppure un altro percorso coerente con il campo "File descrittore repo" nelle Impostazioni).
3. Elenca in files i percorsi relativi dalla root del repo con role, features ed exports (o una breve stringa descrittiva).

Esempio di struttura: [repo_map_model.json](./repo_map_model.json).


Come inserirlo nel repo target e usarlo:
1. Committa repo_map.json nella root (o nella cartella scelta) del branch su cui lavori.
2. Apri Impostazioni in Action Gem e imposta "File descrittore repo" (es. repo_map.json).
3. Vai su Repo e premi Aggiorna: il chip mostrerà il numero di file mappati.
4. In Fix Chat, il descrittore viene usato nella fase di discovery. Se manca o non è valido, l'app fa fallback sull'elenco dei percorsi dell'albero del repository.
5. Mantienilo allineato quando aggiungi o rinomini file (puoi anche chiedere alla Fix Chat di aggiornare repo_map.json insieme alla fix).

[⬆️ Torna su](#indice)

---

<a id="configurazione-api-key-e-reset-totale"></a>

## 🔐 Configurazione API key e reset totale

- Storage: le chiavi (GitHub PAT, Gemini, OpenAI, Anthropic) e le impostazioni passano da SecureSecretsStore (flutter_secure_storage, con EncryptedSharedPreferences su Android e supporto Windows).
- Permessi GitHub Fine-Grained PAT sul repository target:
  - Contents: Read & Write
  - Actions: Read & Write
  - Metadata: Read-only
- Reset totale memoria: in Impostazioni il pulsante "Reset totale memoria" chiede conferma, svuota la cache in memoria e cancella lo storage sicuro, forzando il reinserimento delle chiavi.

[⬆️ Torna su](#indice)

---

<a id="routing-ai-fallback-e-gestione-errori"></a>

## 🤖 Routing AI, fallback e gestione errori

AiRouterService costruisce una catena ordinata a partire da provider e modello preferiti (ModelCatalog.buildOrderedChain).

- Quando "Fallback automatico su quota/token esauriti" è attivo, su 429, quota esaurita, MAX_TOKENS, superamento della finestra di contesto stimata o errori di parsing JSON l'app passa al modello/provider successivo disponibile e registra l'esito nei log di routing in chat.
- Errori come MISSING_GITHUB_PAT, MISSING_AI_KEYS, REPO_NOT_CONFIGURED, CONFLICT_OR_UNPROCESSABLE e ALL_AI_ROUTES_FAILED espongono code, userMessage e suggerimento operativo.

[⬆️ Torna su](#indice)

---

<a id="editor-bozze-commit"></a>

## ✏️ Editor, bozze locali e commit singolo

- **Editor integrato stile GitHub**: leggi e modifica i file del repository con **copia totale o parziale**, **incolla totale o alla selezione** e **download/esportazione** del contenuto.
- **Creazione file e cartelle**: crea nuovi file manualmente indicando il percorso desiderato (con creazione implicita delle cartelle al momento del commit) e gestiscili nello stesso editor.
- **Conferma e push atomico**: conferma le bozze in coda (`NEW` / `MOD`) e invia tutto con **un singolo commit/push** sul branch selezionato.
- **Controllo automatico del kit**: rileva se mancano `scripts/generate_repo_map.py`, `scripts/enrich_repo_map.py`, `.github/workflows/sync-repo-map.yml` o `docs/sync-repo-map.md`.
- **Inserimento da template esterni**: carica i template da `assets/templates/sync_repo_map/` (configurati in `pubspec.yaml`), aggiunge in coda anche l'aggiornamento del `README.md` e include tutto nell'unico commit finale.

[⬆️ Torna su](#indice)

---

<a id="github-actions-e-push-atomico"></a>

## ⚙️ GitHub Actions e push atomico

- Workflow dispatch: legge i file in .github/workflows, individua quelli con workflow_dispatch, estrae inputs (incluse options per i menu a tendina) e invia /dispatches sul branch scelto.
- Push atomico (Git Data API): per i file selezionati in Commit crea i blob UTF-8, genera un nuovo tree su base_tree, crea il commit e aggiorna refs/heads/<branch> con force: false (evitando sovrascritture silenziose in caso di conflitto).

[⬆️ Torna su](#indice)

---

<a id="test-build-release-e-pacchettizzazione"></a>

## 🛠️ Test, build, release e pacchettizzazione

1. Analisi e test unitari:

```bash
flutter pub get
flutter analyze
flutter test
```

2. Android (APK / App Bundle):

```bash
flutter build apk --release
```
oppure

```bash
flutter build appbundle --release
```

3. Windows .exe portatile (ZIP):

```bash
flutter build windows --release
```

Comprimi in .zip la cartella build\windows\x64\runner\Release (contiene action_gem.exe e le DLL di runtime) per distribuirla senza installer.

Pipeline CI/CD completa (.github/workflows/build-release.yml):
- Job meta: estrae la versione da pubspec.yaml e risolve il tag di release (default: last).
- Build paralleli: build-windows (ZIP portatile action_gem-windows-portable-v<ver>.zip con analyze e test) e build-android (APK action_gem-android-v<ver>.apk con analyze e test).
- Job publish-release: verifica con gh release view se la release esiste, elimina i precedenti asset .zip e .apk tramite gh release delete-asset <tag> <asset> --yes e pubblica i nuovi pacchetti sulla release last con softprops/action-gh-release@v2.

[⬆️ Torna su](#indice)

---

<a id="risoluzione-problemi-comuni"></a>

## 🩺 Risoluzione problemi comuni

- 401 / 403 su GitHub: verifica scadenza del PAT, accesso al repository e permessi Contents + Actions.
- Conflitto (409/422) al push: il branch remoto è avanzato; aggiorna in Repo, verifica le modifiche in Commit e riprova.
- Descrittore ignorato: controlla che il percorso in Impostazioni corrisponda esattamente al file presente sul branch e che la sintassi JSON/YAML sia valida.
- Tutti i modelli AI falliscono: controlla le chiavi inserite in Impostazioni o riduci il numero di file target in una singola richiesta.
- Release last senza asset precedenti: il job publish-release verifica con gh release view se il tag esiste e salta la rimozione senza errore al primo avvio.
- Firma APK per distribuzione esterna: configura la keystore in android/app/build.gradle.kts prima di eseguire flutter build apk --release.

[⬆️ Torna su](#indice)

---

## <a id="todo"></a>✅ TO DO

- [ ] Menu sandbox per vedere progetti web
- [x] Aggiunta editor in tab indipendente 
- [x] Più iterazioni su file chiesti a chat IA
- [x] Aggiungere icona app
- [x] Riduzione peso apk
- [x] Cambio nome visualizzato app e modelli gemini predefiniti
- [x] Download file multipiattaforma
- [x] testati review commit con AI con aggiunta editor 



[⬆️ Torna all'indice](#indice)