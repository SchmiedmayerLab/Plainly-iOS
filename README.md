<!--

This source file is part of the Plainly iOS open-source project

SPDX-FileCopyrightText: 2023 Stanford University and the project authors (see CONTRIBUTORS.md)

SPDX-License-Identifier: MIT

-->

# Plainly

[![Build and Test](https://github.com/SchmiedmayerLab/Plainly-iOS/actions/workflows/build-and-test.yml/badge.svg)](https://github.com/SchmiedmayerLab/Plainly-iOS/actions/workflows/build-and-test.yml)
[![Deployment](https://github.com/SchmiedmayerLab/Plainly-iOS/actions/workflows/deployment.yml/badge.svg)](https://github.com/SchmiedmayerLab/Plainly-iOS/actions/workflows/deployment.yml)
[![Codecov](https://codecov.io/gh/SchmiedmayerLab/Plainly-iOS/branch/main/graph/badge.svg?token=9fvSAiFJUY)](https://codecov.io/gh/SchmiedmayerLab/Plainly-iOS)
[![REUSE status](https://api.reuse.software/badge/github.com/SchmiedmayerLab/Plainly-iOS)](https://api.reuse.software/info/github.com/SchmiedmayerLab/Plainly-iOS)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE.md)

## Study Overview

Plainly is an experimental iOS app for a consented Stanford research study. It evaluates whether conversational artificial intelligence can help participants understand FHIR-formatted health records and navigate the healthcare system.

During a study session, participants complete study surveys and can ask questions about health records made available through Apple Health. Plainly generates summaries and explanations using language models; it does not provide medical advice, diagnosis, or treatment.

A study runs in one of two interaction modes. In the chat mode participants type; in the voice mode the chat is replaced by a realtime voice session that listens, hands every turn to the same study chat, and reads the answer back. Tasks, instructions, and surveys are the same in both. A development build can try a study in the other mode with the `--interactionMode voice` launch argument.

> [!IMPORTANT]
> Plainly is only for invited participants who have completed the study consent process. Do not install or use the app outside the study. The signed consent form, HIPAA authorization, and other study information govern participation and the handling of participant information.

<table style="width: 80%">
  <tr>
    <td align="center" width="33.33333%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/Disclaimer~dark.png"><img src="docs/screenshots/Disclaimer.png" alt="Plainly research disclaimer screen" width="80%"/></picture></td>
    <td align="center" width="33.33333%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/Study~dark.png"><img src="docs/screenshots/Study.png" alt="Plainly study home" width="80%"/></picture></td>
    <td align="center" width="33.33333%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/Questionnaire~dark.png"><img src="docs/screenshots/Questionnaire.png" alt="Plainly intake questionnaire" width="80%"/></picture></td>
  </tr>
  <tr>
    <td align="center">Research Disclaimer</td>
    <td align="center">Study</td>
    <td align="center">Questionnaire</td>
  </tr>
  <tr>
    <td align="center" width="33.33333%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/Instructions~dark.png"><img src="docs/screenshots/Instructions.png" alt="Task instructions over the study chat" width="80%"/></picture></td>
    <td align="center" width="33.33333%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/Chat~dark.png"><img src="docs/screenshots/Chat.png" alt="Plainly study chat with a health summary" width="80%"/></picture></td>
    <td align="center" width="33.33333%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/Voice~dark.png"><img src="docs/screenshots/Voice.png" alt="Plainly reading an answer aloud in a voice conversation" width="80%"/></picture></td>
  </tr>
  <tr>
    <td align="center">Task Instructions</td>
    <td align="center">Chat</td>
    <td align="center">Voice</td>
  </tr>
</table>

## Build and Run the Application

You can build and run the application using [Xcode](https://developer.apple.com/xcode/) by opening **Plainly.xcodeproj**.

For development without participant data, the app includes [Synthea](https://pubmed.ncbi.nlm.nih.gov/29025144/)-based synthetic patients.

All chat requests are dispatched to the Firebase `chat` function, which holds the inference credentials and resolves the provider and endpoint from the model identifier a study defines. The app never talks to an inference API directly, so local testing requires either the Firebase emulator (see below) or the staging backend.

When running Plainly via Xcode, these launch arguments control how it starts (configurable via the Run scheme):
- `--mode study`, the default from `UserStudyConfig.plist`: the onboarding ends where participants join a study, with an enrollment code or a study's QR code. In the simulator, a list of the studies stands in for the camera, with a field for the enrollment code a QR code can hold.
- `--mode study:<study-id>` makes every launch about the study with that ID from `PlainlyStudyDefinitions`: a single-session study opens right away, and for a longitudinal one the onboarding takes only its own enrollment and QR codes.
- `--sampleHealthRecords` loads the bundled synthetic patients instead of health records.
- `--simulateOffline` acts as if the device had no internet connection. Plainly needs one for everything, so while offline a notice covers the whole app, sheets included.

A single session, joined with a QR code or a code for a single-session study, lasts until the app is terminated. The next launch signs its anonymous account out, forgets what its screening decided, and shows the onboarding again for the next person. A participant enrolled in a longitudinal study stays signed in.

### Screenshots

Production deployments upload the App Store images in `fastlane/screenshots` with fastlane deliver. To refresh them locally, run `fastlane screenshots` with RocketSim running. The lane captures the welcome, research disclaimer, and study home on iPhone 18 Pro Max, iPad Pro, and both iPhone Duo displays.

The README pictures start at the disclaimer and add the questionnaire, the task instructions, the chat with the Firebase emulator answering, and a voice conversation played by the demo, framed through [RocketSim](https://www.rocketsim.app) in light and dark appearance:

```bash
scripts/readme-screenshots.sh
```

### Firebase End-to-End Test

The Firebase emulator UI test exercises anonymous authentication, streaming chat through the callable function, and study-report upload to Storage without any real inference credentials:

```bash
scripts/run-firebase-e2e.sh
```

The script initializes the `Plainly-Firebase` submodule, starts the local emulators with a deterministic OpenAI-compatible response, and runs only the dedicated end-to-end UI tests: on an iPhone 18 Pro, and on an iPad Pro 13-inch (M5) for the tests that need a wide or rotating window.

To run the app itself against the emulator, launch it with `--useFirebaseEmulator`.
Point the emulator at a real gateway by putting that key in `Plainly-Firebase/functions/.secret.local`, and — since a development key is rarely entitled to every model a deployment uses — pass `--llmModel <identifier>` to request one it can reach instead of the one the study pins.
Both are ignored outside the emulator: the model a study runs on is part of what that study collects.


### UserStudyConfig.plist File

Everything a study *does* — its prompts, tasks, model, retrieval, and chat function — is defined by the `Study` type in `PlainlyStudyDefinitions` and versioned with the code.
The UserStudyConfig.plist file therefore carries only what cannot live in an open-source repository:
- Firebase configuration: connects the app to a Firebase environment for chat responses and study report uploads
- app launch mode: controls how the app behaves upon launch (e.g., whether to directly launch a study)

The file bundled with the repository carries placeholder Firebase credentials and must be regenerated for a real deployment.
Use the `export-config` tool in the PlainlyShared folder to do so:
```bash
swift run PlainlyCLI export-config -f ~/GoogleService-Info.plist ../Plainly/Supporting\ Files/UserStudyConfig.plist
```

Study reports are uploaded to Firebase Storage. A report that cannot be uploaded is kept in Application Support, surfaced on the study home screen, and retried when the participant returns to that screen or relaunches the app.

### Longitudinal Studies

A study can also run over weeks instead of one session. Plainly can offer any number of longitudinal studies next to the single-session ones, each with its own consent, schedule, surveys, model and prompts; a participant takes part in one at a time. To add one:

1. Define it in `PlainlyStudyDefinitions` like any other study, with the `Study` initializer that takes a `Study.Longitudinal`, and list it in `Study.allStudies`.
2. Add its consent document to `Plainly/Resources/Consent/`.
3. Create its enrollment codes with Plainly-Firebase's `create-enrollment-codes` script, which also saves a QR code for each with `--qr-codes`.

`Study.Longitudinal` says how many days the study runs and how many wrap-up days follow, the name of its Markdown consent document, and the surveys it asks outside of any chat. Without a consent document, participants enroll without signing in the app, and the study's enrollment codes need `--consent-outside-app` (see the Plainly-Firebase README). Each `ScheduledSurvey` is due once (`.once(onDay:)`) or repeatedly (`.repeating(every:startingOnDay:)`), counted in calendar days from enrollment; a repeating survey's occurrence stays open until the next one is due, after which an unanswered one counts as missed. A mandatory survey closes every chat until it is answered; starting one says so and offers to open the survey. Once the study ends, chats close, and during the wrap-up participants can still read them and answer a closing survey while the app thanks them and offers to finalize their participation. When the wrap-up is over, or a participant finalizes earlier, the app signs them out and starts over. Development builds offer two to try all of it with: `Study.longitudinalDemo` runs for four weeks, and `Study.dailyCheckInDemo` for one.

Participants join with an enrollment code at the onboarding's last step, after the disclaimer and health records. They type it, or scan a QR code that holds it, which comes from the `create-enrollment-codes` script or, one at a time, from the app's QR code generator. Either way, the server checks the code before the study's consent shows, and the signed PDF goes to `studies/<study>/consents/<uid>/` in Storage before the participant is enrolled. An enrollment code for a single-session study starts a session; that study's QR code can also do so without one. Codes live in Plainly-Firebase's `enrollmentCodes` collection and are checked by its `lookupEnrollmentCode` and `enrollInStudy` functions, which record the enrollment on the participant's `users/<uid>` document.

There is no login. The first launch creates an anonymous Firebase account, and Plainly remembers its id in the keychain so that it never creates another one: a participant whose account went missing is asked to contact the study team, showing the id of the account they had. Chats and survey answers are stored in Firestore under `users/<uid>/chats` and `users/<uid>/surveyResponses`; the app lists the chats most recently active first and restores a chat from the server when it is opened. Messages hold what the participant wrote and the answers they read; the health records the model looked up stay on the device.

### Chat Safety

Plainly-Firebase's `chat` function has a second model check what participants write and what the assistant answers, in single-session, longitudinal and voice chats alike. Its README describes the categories and where the study team finds the flags. The check runs next to the answer and never delays, changes or stops it.

The function sends its verdicts as extra events on the answer's own stream. `FirebaseChatInterceptor` takes them out before the OpenAI client sees the stream and hands them to `ChatSafety`, which keeps them per chat. They are separate from the conversation, so an answer that streams causes no extra view updates.

| Found | What the participant sees |
| --- | --- |
| The participant may be at risk of self-harm | A page with the crisis line to call or text, and emergency services. A notice at the top of the chat keeps it one tap away. |
| The participant may need medical care now | A page with emergency services, the study's urgent care if it has one, and nearby emergency rooms, with a notice as well. |
| An answer gives medical advice | The answer stays and finishes. A notice above the chat says that Plainly gives no medical advice. The participant can put it away. |
| A message could not be checked, or the request failed before it was | A notice that offers help. The participant can put it away. |

A page comes up on its own once per chat and launch of the app; after that, the notice offers it.

The notices do not depend on the answer: they also show when it fails, and the offline notice offers the same help while a chat has one. The home of a single session shows them too, since its chat cannot be opened again. A longitudinal chat shows them again when it is reopened, because the server marks it under `users/<uid>/flaggedChats`. A single session's report names its chat as `metadata.chatId`, which is how its flags are found.

`Study.safetySupport` names the crisis line and the emergency number, 988 and 911 unless a study says otherwise.

> [!WARNING]
> The texts participants see in these cases (`SAFETY_…` in the string catalog) are placeholders. Clinicians and the IRB have to review them, the contacts, and what gets flagged before participants rely on them.

### Screening

A study's initial questionnaire can decide on its own whether the study goes on. It computes one of three codes from Plainly's `screening-outcome` code system, `eligible`, `ineligible` or `needs-attention`, into a hidden item tagged with the `screening-outcome` item code, using an SDC `calculatedExpression`; each rule is computed once into a hidden boolean item the same way, and the pages that follow are gated on those with plain `enableWhen`, so the questionnaire ends on the page that tells the participant what to do and a render never evaluates an expression.

### Study Uploads

Reports land in the production bucket under `studies/<study>/reports/`; older builds put them under `studies/<study>/users/<uid>/`. [`scripts/download-study-uploads.sh`](scripts/download-study-uploads.sh) pulls a study's reports into one flat folder per study, renaming the older ones from their content and upload time so they sort with the rest, and leaves the RAG files alone. `--project` names the Firebase project whose default bucket holds the studies, and `--study all` takes every study in it:

```bash
scripts/download-study-uploads.sh --project <firebase project> --study edu.stanford.LLMonFHIR.gynStudy
```

The script uses the [Google Cloud CLI](https://cloud.google.com/sdk/docs/install), `brew install --cask google-cloud-sdk`, and asks you to sign in the first time. Files go to `study-uploads/<study>/`, which git ignores; a second run only fetches what is new. They contain study data.

Builds before the Next Task fix let participants close a task's questions and move on without answering them, which left those tasks out of their reports. [`scripts/find_skipped_surveys.py`](scripts/find_skipped_surveys.py) lists the reports that miss a task's answers, and which tasks, for every study and every build that was deployed:

```bash
python3 scripts/find_skipped_surveys.py study-uploads --csv skipped.csv
```

It matches each report to the study definitions of the deployed builds, which [`scripts/find_skipped_surveys.definitions.json`](scripts/find_skipped_surveys.definitions.json) holds. A build deployed before the fix ships adds its definitions with `python3 scripts/find_skipped_surveys.py --refresh-definitions .`, which reads them from this checkout and the deployment runs, through `git` and the [GitHub CLI](https://cli.github.com).

## Session Simulation

The PlainlyShared subpackage contains a tool that lets you simulate user chat sessions.

During a simulated chat session, the LLM is provided with the same context and data it would receive during normal app usage, except that the inputs (both the patient's health records and the questions being asked by the user) are predefined.
This allows you to evaluate how different models (or even the same model across multiple conversations) handle various scenarios and situations.

For each simulated session, a report file is generated with the same structure as the report files generated during regular app sessions.

```bash
swift run PlainlyCLI simulate-session config.json output/
```

Simulated sessions reach the model the same way the app does, through the Firebase `chat` function, so the simulator never holds an inference credential. Point it either at a deployed backend or at a local emulator — [the Plainly-Firebase development guide](https://github.com/SchmiedmayerLab/Plainly-Firebase#development) covers configuring the local secrets and starting the emulators.

Session simulation is controlled via a JSON config file. **Credentials are never stored in the config file** — they are read from environment variables at runtime:

| Service | Required env var |
|---------|-----------------|
| `Firebase` | `GOOGLE_CREDENTIALS_PLIST` (path to `GoogleService-Info.plist`) |
| `Firebase-Emulator` | *(none — connects to the local emulator suite)* |

Additional optional environment variables:

| Env var | Default | Effect |
|---------|---------|--------|
| `FIREBASE_REGION` | `us-central1` | Firebase Functions/Auth region |
| `FIREBASE_PROJECT_ID` | `demo-project` | Project ID override for the emulator when `GOOGLE_CREDENTIALS_PLIST` is not set (emulator mode only) |
| `FIREBASE_AUTH_EMULATOR_HOST` | `localhost:9099` | Auth emulator address (`host:port`) |
| `FIREBASE_FUNCTIONS_EMULATOR_HOST` | `localhost:5001` | Functions emulator address (`host:port`) |

Each entry in the JSON config defines the parameters of one simulation:
- `numberOfRuns` — how many times to repeat this session
- `studyId` — the study whose prompts and context to use
- `bundleName` — name of an embedded synthetic patient, or a path to a FHIR bundle JSON file (resolved relative to the config file)
- `model` — the model identifier to request
- `userQuestions` — the questions the simulated patient asks
- `service` *(optional)* — `"Firebase"` or `"Firebase-Emulator"`; if omitted, inferred from the environment (`GOOGLE_CREDENTIALS_PLIST` → Firebase, otherwise Firebase-Emulator)
- `name` *(optional)* — human-readable label used as the output filename prefix
- `comment` *(optional)* — free-form note describing the config, carried through to the report
- `customSystemPrompt` *(optional)* — custom system prompt, replaces the study's default system prompt
- `customResourcePrompt` *(optional)* — custom prompt controlling how individual FHIR resources are summarized

The example config below performs six simulated runs of the `edu.stanford.plainly.gynStudy` study with GPT-4o, three against a deployed backend and three against the local emulator:
```json
[{
    "numberOfRuns": 3,
    "name": "gyn-gpt4o-firebase",
    "studyId": "edu.stanford.plainly.gynStudy",
    "bundleName": "Elena Kim",
    "model": "gpt-4o",
    "service": "Firebase",
    "userQuestions": [
        "Tell me about my recent diagnoses and how they affect my fertility.",
        "How are my hormonal levels?"
    ]
}, {
    "numberOfRuns": 3,
    "name": "gyn-gpt4o-emulator",
    "studyId": "edu.stanford.plainly.gynStudy",
    "bundleName": "Elena Kim",
    "model": "gpt-4o",
    "service": "Firebase-Emulator",
    "userQuestions": [
        "Tell me about my recent diagnoses and how they affect my fertility.",
        "How are my hormonal levels?"
    ]
}]
```

Run against a deployed backend:

```bash
GOOGLE_CREDENTIALS_PLIST=~/GoogleService-Info.plist
swift run PlainlyCLI simulate-session config.json output/
```

Or against the emulator suite, once it is running:

```bash
FIREBASE_PROJECT_ID=...
swift run PlainlyCLI simulate-session config.json output/
```

Reports are saved to a timestamped subdirectory inside the output directory, named `<index>-<name>-<run>.json` (e.g. `00-gyn-gpt4o-firebase-1.json`).

## Contributing

Contributions to this project are welcome. Please make sure to read the [contribution guidelines](https://github.com/SchmiedmayerLab/.github/blob/main/CONTRIBUTING.md) and the [contributor covenant code of conduct](https://github.com/SchmiedmayerLab/.github/blob/main/CODE_OF_CONDUCT.md) first. You can find a list of contributors in the [CONTRIBUTORS.md](CONTRIBUTORS.md) file.

## License

This project is licensed under the MIT License. See [LICENSE.md](LICENSE.md) for more information.

## Citation

If you use this software, please cite it using the metadata in [CITATION.cff](CITATION.cff), which GitHub surfaces through the [*Cite this repository*](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/about-citation-files) button.

## Our Research

For more information, visit the [Schmiedmayer Lab GitHub organization](https://github.com/SchmiedmayerLab).

![Schmiedmayer Lab](https://raw.githubusercontent.com/SchmiedmayerLab/.github/main/assets/footer-light.png#gh-light-mode-only)
![Schmiedmayer Lab](https://raw.githubusercontent.com/SchmiedmayerLab/.github/main/assets/footer-dark.png#gh-dark-mode-only)
