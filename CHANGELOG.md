# Changelog

<!-- Release process:
     1. Bump `CFBundleShortVersionString` in `Murmur/Info.plist` to the new version.
     2. Add a section here describing what changed.
     3. Tag `vX.Y.Z` on main; CI's release.yml overrides the plist from the tag
        anyway, but keeping the plist in sync prevents confusion for local builds. -->

## [Unreleased]

## [0.5.2] — 2026-12-18

Murmur is signed with a Developer ID and notarized by Apple, so macOS opens it without a warning, and it can update itself. The last short word of a sentence (吗, 呢, 吧) is no longer cut off when you let go of the key, so questions keep their question mark. Transcripts stay out of the system log and clipboard history, and dictation works while a file is transcribed.

### Added
- **Murmur can update itself.** A new **Check for Updates…** entry in the menu bar menu looks for a newer version, and Sparkle checks in the background once you agree. Updates come as signed, Apple-notarized DMGs, and Murmur checks each one against its own public key before installing it. On a Mac where you cannot write to `/Applications`, an update needs no administrator password as long as you own Murmur. See `docs/updates.md`.

### Privacy
- **Transcripts no longer go into the system log in readable form.** The first 200 characters of every transcription, the text of rejected decodes, and (with Undo on) the whole inserted text were logged as public. The unified log is kept for days and any administrator, sysdiagnose or Console can read it. They are now private (redacted unless private logging is turned on); the state log gives only the length of the inserted text.
- **Dictated text on the clipboard is marked transient and concealed.** Clipboard managers and history tools that follow the nspasteboard.org convention (Raycast, Paste, Maccy, password managers) no longer keep a copy of every dictation.
- **Temporary audio is not left on disk.** Cancelling, quitting or a crash during a file transcription left the converted 16 kHz copy of the file (about 460 MB for 2 hours) in the temporary folder. The copy is now deleted when the transcription ends or is cancelled, and at launch Murmur deletes any of its WAV files that a crash left there.
- **LLM correction is sent only over https, or over http to this Mac.** Before, plain http to another machine was allowed when no API key was set, so anyone on the same network could read every transcript and change the reply that Murmur types. A server on another machine now needs an https:// URL.
- **A correction that adds a line break or a control character is not used.** The corrected text is typed into whatever app has focus; in a terminal a line break runs the line. The raw transcript is used instead.

### Fixed
- **The last short word of a sentence is no longer cut off.** A final particle such as 吗, 呢, 吧 or 啊 was often lost, and the question mark became a full stop with it. Murmur stopped the microphone the moment you let go of the key, which cut off the end of the word you were still saying. After a key release it now keeps recording while the voice detector still hears speech: at least 0.1 s, and at most 0.6 s so that background talk cannot keep the microphone open. Without the voice detector (the Silero model is not downloaded) it records 0.3 s. On a test set, cutting 200 ms off the end kept the particle in 6 of 12 sentences, and 250 ms or more kept it in none. Hands-free auto-stop is unchanged.
- **Your clipboard comes back after a dictation even when another app touches it.** Murmur pastes through the clipboard and puts your own content back 1.5 s later, but it skipped that whenever anything else wrote to the clipboard meanwhile. Clipboard tools and some input methods write the pasted text again around a paste, so the dictated text stayed on the clipboard. Murmur now looks at what the clipboard holds: if it is still the dictated text, your content comes back; if it is something new you copied, that stays.
- **The microphone permission alert opened the Accessibility settings.** Its Open Settings button now opens Privacy & Security > Microphone.
- **Sleep no longer stops a file transcription.** Since 0.5.1 the engine is a separate process, and releasing the model at sleep ended it mid-transcription, so the entry failed. The release now waits for the transcription to finish, and a file transcription keeps the Mac from idle sleep.
- **Cancelling a Retry keeps the failed entry and its recording.** Before, it deleted both, though the failure had kept the recording for a retry.
- **Switching streaming on or off while recording no longer loses the dictation.** The stop followed the new setting, found no session, waited 50 s and dropped the recording. The stop now follows the mode the recording started in.
- **A paragraph break is kept when the speech right after a long silence decodes to nothing** (a cough, a click). The two paragraphs around it were merged.
- **Finishing a file transcription no longer resets a dictation.** The end of a file put Murmur back to idle even when the "Transcribing" state belonged to a dictation that was still running.
- **Cancelling a file transcription no longer fails other requests to the engine.** Murmur now sends the engine one request at a time. Cancelling a request that waits only removes it; cancelling the one that runs ends the engine, and the waiting requests continue in a new one. Before, a cancel ended the engine with everything in it.
- **The model preload is no longer cancelled by the next recording start.** Each recording start cancelled the preload that the one before had started, and a cancel ended the speech engine while it loaded the model.
- **The Transcription window now tells you when something goes wrong.** Before, most of these sent you back to the start screen without a word. A banner now says what happened and what to do: a file format Murmur can't open, a file it can't read, a file longer than 2 hours, not enough free disk space, a recording that failed to start or stop, a start refused because a dictation is running, a failed transcription, and a recording that reached 2 hours while another file was transcribed. When the failed transcription was of your own recording, the banner has **Try Again**. VoiceOver reads the banner.
- **Closing the Transcription window no longer loses a running transcription.** Reopened, the window showed "Transcribing" with no progress, its Cancel did nothing, and the result appeared only in the history list. The window now keeps its progress, Cancel, result and banner when you close and reopen it.
- The recording screen no longer says "Voice input paused". Voice input works while you record.

### Changed
- **Voice activity detection downloads with the speech model and is on by default.** The Silero model (2 MB) was an opt-in download, so most people never got the end-of-speech detection that the key-release tail and hands-free auto-stop rely on. It now downloads with the speech model, and at launch for installs that lack it, unless you turned it off. A failed download does not affect the speech model. You can turn it off in Settings.
- **Dictation set-up can wait.** Onboarding now asks first for what both dictation and transcription need: the microphone and the speech model. Accessibility, which only dictation needs (to type into other apps), comes after, and can be skipped by someone who only transcribes recordings. **Set Up Dictation…** in the menu bar picks it up later; it shows while Murmur has no Accessibility access. A shortcut pressed without it no longer says "Murmur needs accessibility access to work": the alert says that only dictation needs it, and its button opens the same set-up. Setting up dictation later leaves Launch at login as you set it.
- **Dictation works while a file is transcribed.** Murmur now sends a long file to the engine a piece at a time (up to 40 s of audio each), and a dictation goes in between: it waits only for the piece the engine is on. In a test the dictation's text came 1 s after it was asked for; the worst case is about 15 s. The file only gets slower, by the time the dictation takes, and its transcript is the same as before. A dictation made during a file has no live preview: a preview pass every second would go ahead of each piece and stall the file.
- **Cancelling a file transcription lets the piece the engine is on finish** (a few seconds), so the engine keeps the model for your next dictation. Before, cancelling ended the engine at once.
- **Start Transcription during a dictation is refused with a message.** The file's first piece would delay the dictation's final text; start the file again when the dictation is done.
- A build without the engine process (the helper is missing from the app) still pauses voice input during a file transcription. A hotkey press then says "Transcribing a file" at once, and no longer asks for the microphone.

## [0.5.1] — 2026-10-16

Murmur gives its memory back when you are not dictating: the speech engine runs in a helper process that ends after 5 idle minutes. File transcriptions have time stamps and can be exported as subtitles, no longer lose speech when the model gets stuck repeating, and can be retried. Streaming has one mode.

### Added
- **Time stamps in file transcriptions.** Each stretch of speech in the transcript starts with `[mm:ss]`. A stretch ends at a pause of 1 s once it is 10 s long, at every silence of 2 s (which also starts a paragraph), and after 40 s at the latest. The model gives no word times, so the stamps come from where Murmur cuts the audio: on three mixed Chinese–English conversations (56 min) they were 0.1 s from where the speaker started (median; 0.17 s for 9 in 10), one about every 13 to 19 s. Accuracy is unchanged (14.6% vs 14.4% errors) and transcription is 6% faster. A **Timestamps** switch in the result view turns them off; Copy All and Export .txt follow it. **Export .srt** saves the transcript as subtitles. Entries transcribed before this version have no time stamps.
- **Retry for a failed file transcription.** When transcription of a recording made in the Transcription window fails, the recording is kept. The history context menu and the result view now have Retry, which transcribes it again into the same entry.

### Changed
- **Murmur uses much less memory when you are not dictating.** The speech model holds 1.7 GB when loaded and up to about 4 GB after use. It was loaded at launch and kept for good. It is now loaded when a recording starts, while you speak, and released after 5 minutes without use.
- **The speech engine runs in a helper process, `MurmurEngine`.** The runtime keeps most of its memory for as long as its process lives, so releasing the model inside the app still left about 0.8 GB behind. The app now starts the helper at the first dictation and ends it after 5 idle minutes, which returns all of it. Measured: the app's side of the engine takes 4 MB; the helper takes 1.7 to 4 GB while it runs and nothing after. Cancelling a file transcription, or a transcription that times out, now stops the work at once, because the app ends the helper.
- **File transcription reads the file from disk a piece at a time.** A two-hour file took 440 MB for the whole run and 880 MB while it loaded; now at most one 40-second piece is in memory. A file that is not 16 kHz mono WAV is converted once to a temporary file, which is deleted when the transcription ends. The transcript of a WAV file is unchanged. The transcript of a compressed file can differ in a few words, because its audio is now decoded in pieces and the samples differ in their last bit.

### Accessibility
- **VoiceOver hears the end of a dictation.** The pill never takes focus, so VoiceOver did not read it. Murmur now announces "Transcribing", "Inserted" and errors. Nothing is announced while the microphone is open.
- **Escape leaves the shortcut recorder.** Before, the only way out with the keyboard was to record a new shortcut.
- Settings switches, sliders and text fields, the Cancel button on the pill, the status icons in the Transcription window and its progress bar have names for VoiceOver. The live preview bubble is hidden from VoiceOver.
- Pulsing icons stop when Reduce Motion is on.
- The menu-bar item says its state to VoiceOver ("Murmur, recording"), not only through its icon.
- A click on a row of the Recent window shows "Copied" on the row and says it to VoiceOver.
- Export in the Transcription window answers to ⌘S as shown. The ⌘C hint on Copy All is gone: ⌘C copies the selected text.

### Fixed
- **A transcript could lose up to 40 s of speech to a repetition loop.** The model sometimes gets stuck on a few characters ("Then I, I, I, I, …") until the end of a piece, and the rest of the piece is lost. In a 39 s piece of a test conversation, about 330 characters were lost this way. Decoding again from 10 ms later gives the full text, as for the other decode failures Murmur already retries. A unit of up to 20 characters said 8 times or more, over 24 characters or more, now counts as a loop and is decoded again. If every retry loops, the loop is cut down to 3 repeats. In three test conversations (56 min) the check caught the loops at all 4 places where one occurred, and the retry recovered each of them. Over those conversations the error rate fell from 15.9% to 13.9%; none of the 1,082 human-written reference lines would trip it.
- **Onboarding did not save the replacement shortcut.** On the "Hotkey Conflict Detected" screen, the shortcut you recorded was not put into effect, so Ctrl+Space stayed the hotkey.
- **A second recording could start while the first start was stuck.** When the audio engine took more than 5 s to start, pressing the hotkey again entered the engine a second time. A new start is now refused until the stuck one returns.

### Security
- **Model checksums are fixed in the app.** The download took the checksums to verify against from the Hugging Face file listing. The app now also holds the checksum of every model file and rejects a listing that disagrees.

### Removed
- **Type-as-you-speak streaming.** With the preview bubble off, streaming typed the text into the app while you spoke and corrected it afterwards. That worked only in apps that let Murmur replace text, wrote unconfirmed words into the document, and skipped the correction step. Streaming now always shows the bubble and inserts once. Settings → Experimental no longer has "Preview bubble" and "Focus timeout".
- Launch no longer writes a manifest for model files that have none. Only a download that passed verification makes a model usable.

## [0.5.0] — 2026-10-10

Murmur now runs a single speech model, Qwen3-ASR, and streaming shows a live preview instead of typing as you speak.

### Changed
- **One speech model: Qwen3-ASR-0.6B.** Murmur now runs Alibaba's [Qwen3-ASR-0.6B](https://github.com/QwenLM/Qwen3-ASR) (int8, through the vendored sherpa-onnx, ~0.99 GB) for everything: dictation, streaming and file transcription. It recognises the spoken language itself and writes its own punctuation.
  - In an offline benchmark against the previous Chinese engine, FireRedASR2-AED (ASCEND conversational + FLEURS read Mandarin, ~1,360 utterances, mixed error rate), it was slightly better on pure Chinese (6.99 vs 7.99, and 4.35 vs 5.35) and slightly worse on Chinese-English mixed speech (14.13 vs 12.77), and about 5× faster (a 14.7 s clip in ~1.0 s vs ~5.1 s on an M5 Max).
  - Accuracy for all 30 languages the model lists was measured on FLEURS clips: eleven work well, eight are usable, and eleven are poor and not offered. See the README.
- **Streaming shows its text in a floating bubble and inserts once at the end.** While you speak, the audio so far is re-transcribed every second and the words two consecutive passes agree on appear in a bubble below the pill (LocalAgreement-2, from the stable-prefix work in PR #2), a second or two behind your voice. Nothing is typed into the app. When you stop, the full recording is transcribed once more, goes through the same optional correction step as non-streaming input, and is inserted in a single paste — in every app, with Recent and Undo. If the final pass fails, the streamed text is inserted. Settings → Experimental → Preview bubble turns the bubble off and types as you speak instead.
- **Model downloads no longer need Python.** Murmur lists the model files through `URLSession` and fetches them with the system `/usr/bin/curl`, resuming partial files. Both use the macOS keychain for TLS trust, so Cloudflare WARP / Zero Trust needs no custom CA bundle. Previously a download first built a Python environment and `pip install`ed eight packages (including PyTorch); any failure there surfaced as "Setup failed. Please check your internet connection."
- **"Languages you speak" replaces the language picker.** The model detects the language of each recording itself, and the runtime Murmur uses has no way to restrict it, so there is no longer anything to select. Settings → General → Languages you speak is a multi-select list of the 19 languages Murmur supports, all on by default. Turning off the ones you never speak makes Murmur double-check a result that comes back in a writing system none of your languages uses: it decodes again, and keeps the text if the second pass agrees. Speech in a language you turned off is therefore still typed — previously, speaking Japanese with a Chinese or English setting produced nothing at all. The language switcher in the menu bar, the language picker in the file-transcription dialog and the language badge on the recording pill are gone. The model lists 30 languages; eleven measured at 40–75% word error and are not offered. The README has the figures for all 30.
- **Settings → Model is one "Speech Model" section** with status, download, re-download and delete. Onboarding downloads the same model (~1 GB instead of ~1.5 GB).
- **Long files are split at pauses.** File transcription skips silences of 2 s or more and turns them into paragraph breaks, with or without the VAD add-on. The VAD add-on is now used only for the live silence gate and hands-free auto-stop.

### Added
- **Search in the Recent window.** The menu-bar Recent window has a search field. It matches the inserted text and, when correction changed it, the original transcript too.
- **Local session metrics.** Each dictation appends one JSON line to `~/Library/Application Support/Murmur/session-metrics.jsonl`: mode, outcome (inserted, silence-gated, cancelled, failed), time from stop to final text, and for streaming the time to the first visible word and how much the streamed text differed from the final pass. Nothing leaves the Mac.
- **CI runs the test suite** on every pull request and push to `main`.

### Security
- **The speech model is verified before use.** Downloads are pinned to a fixed revision of the model repository instead of following its `main` branch, and every file is checked against that revision's listing (SHA-256 for the model files) before the model is marked ready. A file that does not match is deleted and reported as corrupt.
- **A failed file can no longer pass as a complete download.** `curl` was given several files in one call and reported only the last one's result, so a model with a missing or truncated file could be accepted. The download now stops at the first failure and re-checks every file.
- **Hardened download**: file names from the remote listing cannot escape the model folder, the user's `~/.curlrc` is ignored, and redirects are limited to HTTPS.
- **The LLM corrector** no longer logs transcript text publicly and refuses to send an API key over plain HTTP to a non-local host.
- **Release workflow**: third-party actions are pinned to commits, and the tests run before a release is built.

### Removed
- **The Cohere Transcribe ("Standard") and FireRedASR2 engines**, the engine picker, and the "Use FireRed for Chinese" toggle.
- **The rule-based punctuation clean-up step.** It was never switched on in a released build, and Qwen3-ASR already produces the punctuation and casing it added.
- **The ASR Punctuation add-on** (CT-Transformer). Qwen3-ASR punctuates its own output; the add-on doubled every mark when run on it.
- **"Auto-detect language" (re-transcribe on mismatch).** It existed to correct Cohere when its language constraint was wrong; Qwen3-ASR has no such constraint.
- **All Python**: the legacy transcription bridge, `transcribe.py`, `requirements.txt`, the spike scripts and the ONNX Runtime Float16 patch step. Building is now `swift build`.
- Model folders from the removed engines are no longer read. Settings → Model → Old Models shows how much space they take and removes them (`Models-ONNX`, `Models-FireRed`, `Models-PuncCT`, `Models-LID`, `Models-Whisper`, the Python environment).

### Fixed
- **Transcribing an uploaded file deleted the original.** After a successful file transcription Murmur removed the audio file, which is right for its own recordings and wrong for a file the user picked or dropped. Only recordings Murmur made itself are ever deleted now.
- **A dictation was lost when the microphone changed or the Mac slept mid-recording**, and leftover timers could stop the next recording early. The audio captured so far is now kept and transcribed.
- **A recording start that failed left the hotkey out of step**: Escape stayed captured system-wide and the next hotkey press did nothing. With streaming on, the following dictation could also re-insert the previous one's text.
- **With Undo enabled, starting a new recording within five seconds of an insertion could leave it unstoppable.** Pressing Cmd+Z also undid twice.
- **Each dictation's recording was left in the temporary folder.** It is now deleted once transcribed.
- **Streaming**: results from a cancelled or timed-out session can no longer leak into the next one; the timeout on the final pass now actually fires; the live preview no longer stalls when the model revises the last word shown, and no longer loses a second of audio when a long window is reset.
- **File transcription**: a recording that hit the two-hour limit is now offered for transcription instead of being stranded; an interrupted one is marked failed at next launch.
- **Cancelling a model download** now ends as "not downloaded" rather than an error.
- **Sleep and wake** now unload and reload the model as intended (the observers were registered on the wrong notification centre).
- **Qwen3-ASR occasionally returned garbage for ordinary speech** — a few characters of template debris (`<asr_text>system…`, `�斯系统`) or text in an unrelated script. The int8 model has a rare input-sensitive failure: the same clip shifted by one sample transcribes correctly. Murmur detects debris, wrong-script text and near-empty output for audible speech, and decodes again from 10 ms later. Leaked markers are also stripped.
- **Long recordings were cut off.** A single decode is bounded by the model's context. Recordings over 40 s are decoded in pieces split at the quietest point near each boundary.
- **Type-as-you-speak streaming repeated some phrases and lost others** (Preview bubble off). Pastes ran from independent tasks and returned as soon as Cmd+V was posted, so two pieces confirmed close together both pasted whichever reached the clipboard last. Pastes now run one at a time, wait for the target app, and coalesce what queues up; the clipboard is saved once per run and restored after the last paste. The end-of-recording correction, which a premature cursor check had been disabling, runs again, and the closing words are no longer dropped.

## [0.4.10] — 2026-05-01

### Fixed
- **Fast 1-word utterances ("yes", "好", "ok") were silently dropped.** Silero requires 0.25 s of sustained ≥ 0.5 prob frames to *open* a speech segment, so a 150–200 ms word never registered — `endOfStream()` returned empty, the silence gate fired, the WAV was deleted with no transcription. Added a short-utterance backstop in `AudioService.stopRecording`: if VAD found nothing but the recording is ≤ 2 s and peak RMS is ≥ −50 dB (whisper level), the audio still goes to Cohere. Long recordings with no VAD segment continue to short-circuit as silence — the backstop only kicks in for short clips where Silero's open-threshold can plausibly miss a real word.

## [0.4.9] — 2026-05-01

### Removed
- **Settings → Model → Transcription Cleanup section.** Rule-based punctuation/casing toggle was rarely useful and added noise to the Model tab. The underlying `PunctuationCleanupService` is unchanged; only the UI control is gone. The `cleanupTranscription` UserDefaults key is no longer read.
- **Settings → General → Network (Advanced) section.** Custom CA bundle picker was a niche WARP/Zero-Trust escape hatch that almost no user touched. The auto-generated keychain bundle (introduced in 0.3.5) handles the same case automatically, plus `SSL_CERT_FILE` / `REQUESTS_CA_BUNDLE` env vars still work for manual override. The `customCABundlePath` UserDefaults key is no longer read.

## [0.4.8] — 2026-05-01

### Changed
- **Streaming chunks no longer break mid-sentence.** The streaming VAD's `minSilenceDurationSeconds` was using Silero's 0.25 s default, which closes a segment on a mid-sentence breath — so a single utterance was getting transcribed in halves. Bumped to 0.8 s; now spans typical commas / breath pauses so a chunk only delivers on a real sentence-end pause. `maxSpeechDurationSeconds=8` still caps long monologues. Affects only `StreamingTranscriptionCoordinator`'s VAD; the live PTT and hands-free auto-stop VAD instances are unchanged.

## [0.4.7] — 2026-05-01

### Fixed
- **Hands-free auto-stop fired mid-utterance and / or never fired in noisy rooms.** Two failure modes from the same root cause: the polling logic gated the silence timer on instantaneous RMS thresholds (relative to a rolling noise floor) and `vad.isCurrentlySpeech`. Both signals are jittery — between-word pauses look like silence, ambient bumps look like speech — so the timer either reset mid-phrase or stayed stuck in a "neither speech nor silent" limbo and never fired. Replaced with a segment-close-event approach: poll `vad.popSegments` at 10 Hz, anchor the trailing-silence timer to the timestamp of the most recent segment that *Silero itself* declared closed (which already requires `minSilenceDuration` of low-probability frames), and gate fire on `!vad.isCurrentlySpeech`. Robust to between-word pauses (segment is still open during them) and to noisy environments (Silero waits for a real silence interval before closing). RMS-based logic dropped entirely from the auto-stop path.
- **Post-recording silence gate could falsely flag empty when hands-free was on.** The new polling drains segments out of Silero's queue, so by stop time `endOfStream()` only sees the residual in-progress segment. Added `AudioService.hadAnySpeechSegment` (set whenever the polling task pops anything) and OR'd it into the gate's emptiness check.

## [0.4.6] — 2026-05-01

### Changed
- **Hands-free trailing-silence slider raised to 1.0 – 10.0 s** (was 1.0 – 3.0 s). Three seconds is too short for thinking between sentences in a slow dictation flow — feedback from real use was that the auto-stop fired before the user was ready for the next utterance. Detection thresholds (RMS noise floor, speech / silence margins) are unchanged; only the configurable upper bound moved.

## [0.4.5] — 2026-05-01

### Fixed
- **Hands-free required two hotkey presses to start the next recording.** When auto-stop fired, only `AppCoordinator.state` and `AudioService` knew the recording had ended — `HotkeyService.isRecording` stayed `true`. The next hotkey press toggled it back to `false` and emitted `.stopRecording` (a no-op at the coordinator since state was already `.idle`); only the press *after that* emitted `.startRecording`. Added `HotkeyService.notifyRecordingStopped()` and called it from both auto-stop callbacks (V1 and streaming) so the hotkey's internal state stays in sync with the coordinator.

## [0.4.4] — 2026-05-01

### Fixed
- **Hands-free auto-stop fired internally but never reached the coordinator.** Diagnosed from a noisy-environment session where Console showed `Hands-free auto-stop: 2.00s silence (rms -17.7 dB, floor -23.1 dB)` followed by 18 seconds of nothing — recording only stopped when the user manually pressed the hotkey. The signal path used an `AsyncStream<Void>` shared across recordings; back-to-back stop/start cycles race on the iterator lifecycle (the cancelled task's iterator can grab the next yield before the new task's iterator becomes active, silently dropping the event). Replaced with a plain callback `AudioService.onAutoStop` set per recording and cleared on stop/cancel. No iterator, no race.

## [0.4.3] — 2026-05-01

### Fixed
- **Hands-free auto-stop still failed in genuinely noisy environments.** v0.4.2 used a fixed -50 dB silence floor — that breaks in cafés, open offices, anywhere the ambient level itself sits above the floor, since neither VAD nor RMS ever crosses the threshold. `AudioService.runHandsFreeAutoStop` now keeps a rolling 30 s window of RMS samples, estimates the noise floor as the 10th percentile, and treats speech as ≥ 8 dB above the floor / silence as within 4 dB of it. Adapts to quiet rooms and loud rooms without tuning.

## [0.4.2] — 2026-05-01

### Fixed
- **Hands-free auto-stop never fired on noisy mics.** The trailing-silence timer polled `VadService.isCurrentlySpeech` only — Silero's 0.5 probability threshold can stick on for environments with persistent background noise (HVAC, fan, room tone), preventing the timer from ever starting. `AudioService.runHandsFreeAutoStop` now combines VAD's live flag with instantaneous RMS (calibrated against the same -50 dB floor as the post-recording silence gate). `sawSpeech` requires both signals to agree it's speech, so a noisy room can't trigger an instant premature stop; the trailing-silence timer runs whenever either signal indicates silence, so a stuck-on VAD no longer blocks the auto-stop.

### Changed
- **Settings warns when hands-free is enabled without VAD.** Picking the hands-free recording mode now auto-attempts `setUseVAD(true)` (no-op if the Silero model isn't downloaded). When VAD remains off, an inline orange caption under the auto-stop slider tells the user to enable VAD in the Model tab — previously the mode silently no-opped at recording time and the pill stayed in `recording` forever.
- **Menu bar label is icon-only.** `MenuBarExtra` label switched from `.titleAndIcon` to `.iconOnly`. The "Murmur" string is kept on the underlying `Label` for accessibility but no longer takes menu bar real estate.

## [0.4.1] — 2026-04-29

### Added
- **Settings → Voice Activity Detection toggle.** Flipping ON downloads the Silero VAD model (~2 MB) if missing and wires it into all four consumers — live PTT silence gate, hands-free auto-stop, V3 streaming chunk boundaries, and long-audio chunking + paragraph breaks. OFF cleanly tears down the wiring and reverts to the legacy paths. Mirrors the ASR-punctuation toggle pattern: persisted in `UserDefaults` under `useVAD`, downgraded to OFF on launch if the model isn't on disk.

## [0.4.0] — 2026-04-29

### Added
- **Voice Activity Detection across all transcription paths.** Silero VAD (~2 MB ONNX, lazy-downloaded as `AuxiliaryModel.sileroVad`) now drives endpointing app-wide. New `VadService` wraps the vendored `SherpaOnnxVoiceActivityDetectorWrapper`; `AudioService`, `AudioBufferAccumulator`, `StreamingTranscriptionCoordinator`, and `NativeTranscriptionService` all consume it with graceful fallback to the legacy paths when the model is missing.
- **Hands-free recording mode.** New `RecordingMode.handsFree` in Settings → Recording → Mode. Tap the hotkey to start; recording auto-stops after a configurable trailing-silence window (slider, 1.0–3.0 s, default 1.5 s). Push-to-talk and toggle modes preserved; hands-free is opt-in.
- **VAD-driven streaming chunks (V3).** `AudioBufferAccumulator` accepts a `VadService` and emits one chunk per detected speech segment instead of fixed 3-second slices. Cap raised to 8 s `maxSpeechDuration` for ASR context. Cleaner clause boundaries, fewer mid-word breaks.
- **VAD-driven long-audio chunking + paragraph breaks.** `NativeTranscriptionService.transcribeLong` runs a one-shot VAD pass over loaded audio, merges speech segments into windows up to 30 s (silence dropped from inference input), and inserts `\n\n` between windows separated by ≥ 2 s — implements the heuristic from `docs/specs/meeting-transcription.md:184`. Falls back to fixed 30 s + 5 s overlap when VAD is unavailable.

### Changed
- **Live silence gate is now Silero-driven, not peak-RMS.** When the VAD model is on disk, `AudioService.stopRecording` consults `VadService.endOfStream()` instead of the -65 dB peak floor. Quiet-speech misfires from voice-processing AGC artefacts go away. Legacy peak-RMS gate retained as fallback for cold-start before the model is downloaded.

### Notes
- The VAD model auto-attaches at app boot when `~/Library/Application Support/Murmur/Models-SileroVAD/onnx/model.onnx` exists. A Settings toggle to trigger the download is a follow-up.
- `Murmur/Services/ONNXTranscriptionBackend.swift` gained an inline pointer to `Scripts/patch-ort-float16.sh` so future readers know where the `.float16` enum case originates (the patch is run by `release.yml` after `swift package resolve`).

## [0.3.5] — 2026-04-26

### Fixed
- **Model download failed silently under Cloudflare WARP / Zero Trust.** Two compounding problems: (1) the v0.3.4 fix pointed Python at `/etc/ssl/cert.pem`, which on macOS is an Apple-shipped static bundle — *not* regenerated from the System keychain, so WARP's intercepting root was never trusted; (2) the Python subprocess only printed output after termination, so a hung TLS handshake produced zero log signal until eventual timeout. Both fixed: Murmur now builds `~/Library/Application Support/Murmur/cabundle.pem` once per launch by concatenating certifi's defaults with anchor certs dumped from `/Library/Keychains/System.keychain` and `/System/Library/Keychains/SystemRootCertificates.keychain` via `security find-certificate -a -p`. That bundle picks up any user-installed roots (including Cloudflare WARP / Zero Trust). Subprocess stdout/stderr are now streamed line-by-line into the unified log (`py>` / `py!` prefixes), and the download script prints probe markers and tags exceptions with their type so failures stop being invisible.

### Added
- **Settings → General → Network (Advanced) → Custom CA bundle.** File picker for a `.pem`/`.crt`/`.cer` containing the root(s) you want trusted during model downloads. Overrides the auto-generated bundle. Useful for enterprise environments where the keychain dump is incomplete or you keep your own portable PEM. Stored in `UserDefaults` under `customCABundlePath`.

### Resolution order for the CA bundle
1. `customCABundlePath` from Settings, if set and the file exists.
2. `SSL_CERT_FILE` / `REQUESTS_CA_BUNDLE` if you launched Murmur with them pre-set.
3. The auto-generated keychain-aware bundle.

## [0.3.4] — 2026-04-26

### Fixed
- **Model download failed under Cloudflare WARP / Zero Trust** with `CERTIFICATE_VERIFY_FAILED`. *(Superseded by 0.3.5 — the fix pointed at `/etc/ssl/cert.pem`, which on macOS does not include user-installed keychain roots.)*

## [0.3.3] — 2026-04-26

### Performance
- **FireRed transcription ~17% faster** by passing `numThreads: 4` to sherpa-onnx (default was 1 — single-threaded CPU inference for a 1B-param int8 ONNX). Measured on the spike's 14.7 s reference clip: RTF 0.545 → 0.450. CoreML execution provider was *evaluated and rejected* — it's ~15× slower on this int8 model because most ops can't be delegated and the fallback path is slow. 8 threads was also evaluated and is slightly *worse* than 4 due to perf-cluster contention. See `run_speed_sweep.py` in the spike workspace.

## [0.3.2] — 2026-04-26

### Fixed
- **ASR punctuation skipped on Chinese speech when IME was English**. Two stacked bugs both rooted in trusting the IME-derived language hint instead of the actual transcript content:
  1. `routedTranscribeV1` tagged FireRed transcripts with the *input language hint* — so an English IME + Chinese audio yielded `result.language = .english`. The auto-detect retry then logged "english matched — no retry" even though the transcript was 中文.
  2. `applyASRPunctuationIfEnabled` skipped when `language == "en"` to avoid the CT-Transformer appending a Chinese 。 to pure-English text. Combined with #1, Chinese audio under English IME got no punctuation at all.

  Both checks now look at content: FireRed transcripts are tagged by CJK-character ratio (mirrors `NativeTranscriptionService.detectLanguage`), and ASR-punc runs whenever the transcript contains CJK Unified Ideographs (and no Japanese hiragana/katakana, since CT-Transformer is zh-en only).

## [0.3.1] — 2026-04-26

### Removed
- **HuggingFace ("High Quality") and Whisper backends**. Both were rarely-chosen alternatives to the default Cohere ONNX backend. Murmur now ships with two backends: **Standard** (Cohere ONNX, multilingual) and **FireRed** (Chinese-first). Existing users on `huggingface` or `whisper` backends are auto-migrated to `onnx` on next launch (the `ModelBackend.init(rawValue:)` lookup falls back to `.onnx` for unknown raw values). The on-disk `~/Library/Application Support/Murmur/Models/` (HF) and `Models-Whisper/` directories are left untouched — delete them manually to reclaim disk if you used those backends. Onboarding's HuggingFace-login step is gone too (Cohere ONNX repo is public, no token needed). Settings → Speech Engine is now a flat two-row picker, no Advanced disclosure.

### Added
- **Version label in Settings** (General tab footer) reads `CFBundleShortVersionString` from `Info.plist`. Helpful when filing bug reports.

### Fixed
- **Duplicate Settings windows** — fast clicks during the close animation could leave two windows on screen simultaneously. The reuse path no longer requires `isVisible == true`; any prior NSWindow (with `isReleasedWhenClosed = false`) is brought back to front instead. Same fix applied to Recent Transcriptions.

## [0.3.0] — 2026-04-26

### Added
- **ASR Punctuation** as an opt-in toggle in Settings → ASR Punctuation. Runs the [sherpa-onnx CT-Transformer](https://huggingface.co/csukuangfj/sherpa-onnx-punct-ct-transformer-zh-en-vocab272727-2024-04-12) zh-en model on the bare ASR transcript at ~1 ms per clip, inserting `，。？！` into otherwise unpunctuated output. Particularly useful with FireRed (which never emits punctuation on its own); harmless with Cohere (whose punctuation is preserved unchanged — the model is conservative on already-punctuated text). Skipped for pure-English audio (the zh-dominant CT-Transformer otherwise appends a Chinese 。 in English context). ~280 MB aux model, downloaded on demand. Recommended for Chinese users together with the FireRed backend.
- **Post-transcription cleanup** as an opt-in toggle in Settings → Model. After V1 transcription succeeds and before text is injected, the cleanup service applies rule-based fixes on a 250 ms hard cap; any timeout or error silently falls back to the raw text.
  - **English:** sentence-initial capitalisation, capitalisation after `.?!` + whitespace, standalone "i" → "I" (word-boundary, no proper-noun gazetteer), terminal period if missing, leading/trailing whitespace trim.
  - **Chinese:** appends `。` if the text doesn't already end in a recognised CJK or Western terminal (or closing CJK quote/bracket); converts a trailing ASCII `.` `?` `!` to the full-width equivalent (`。` `？` `！`); leaves mid-text ASCII punctuation alone so embedded Latin fragments like "Python 3.11" are preserved.
  - Japanese, Korean, and any other language code pass through unchanged.
  - V3 streaming is deliberately excluded from cleanup; only the V1 full-pass path runs it.
- **FireRed Chinese ASR backend** as a 4th engine option, plus an opt-in "Use FireRed for Chinese transcription" toggle visible under Cohere backends. Both routes share the same on-disk FireRed model files (`csukuangfj2/sherpa-onnx-fire-red-asr2-zh_en-int8-2026-02-26`, ~1.24 GB).
  - **Quality:** in spike testing on SenseVoice's `asr_example_cn_en.wav` Chinese-English mixed sample, FireRed achieved 8.94% CER vs Cohere's 22.76% (zh prompt). FireRed preserves character-level fidelity including English code-switching ("做 machine learning 做 deep learning…"); Cohere paraphrases.
  - **Routing:** Toggle ON: V1 Chinese audio routes to FireRed; English and other languages stay on Cohere. FireRed backend: Chinese + English use FireRed; other languages auto-fallback to Cohere ONNX (also requires Cohere ONNX downloaded).
  - **V3 streaming unchanged:** sherpa-onnx FireRedASR2-AED has no streaming mode; V3 always uses Cohere regardless of toggle/backend.
  - **Bundling:** Adds vendored sherpa-onnx v1.12.40 macOS xcframework (~42 MB compressed in repo, links to existing `onnxruntime-swift-package-manager` — no duplicate ONNX runtime).

### Fixed
- **Local-LLM correction with reasoning models (Qwen3, DeepSeek-R1, OpenAI o1-style)** silently produced empty output, causing every correction to fall back to the raw transcript and effectively disabling punctuation/sound-alike fixes. Root cause: those models put their answer in `message.reasoning` and leave `message.content` null, which the correction safety-rail reads as empty and discards. The OpenAI-compatible corrector now sends `chat_template_kwargs={enable_thinking: false}` so reasoning models emit their answer directly into `content`. Backends that don't honour this kwarg (Ollama, plain llama.cpp) ignore it harmlessly.

## [0.2.4] — 2026-04-25

### Added
- Audio-based language identification (LID) as an opt-in auxiliary model. When enabled, the app runs a locally-installed Whisper-tiny ONNX encoder + one decoder step on the first 5 s of the recording to pick a language before handing audio to Cohere. Falls through to the existing IME-based resolver on any failure or low-confidence result. Streaming V3 deliberately skips LID to avoid pre-roll latency. Opt-in via a new Settings section that downloads the ~40 MB auxiliary model on demand.

### Fixed
- CoreAudio error -10868 (`kAudioUnitErr_FormatNotSupported`) after the app sat idle through sleep/wake or an audio route change (e.g. Bluetooth mic disconnect, display-with-mic sleep). `AudioService` now observes `AVAudioEngineConfigurationChange` and `NSWorkspace.didWakeNotification`, calls `engine.reset()` before the next `startRecording` when either has fired, and reads the live hardware format at record-start instead of relying on the first-buffer format. Early-fails with a clear "No audio input available" message when no input device is present.

### Changed
- Coordinator state and error logs promoted to `.public` privacy so Console.app / `log stream` no longer redacts them as `<private>`, unblocking diagnosis of sleep/wake failures.

(Note: v0.2.3 tag was claimed upstream by an earlier handoff-docs commit on 2026-04-19; 0.2.4 absorbs both the earlier 0.2.3 feature set below and the sleep/wake + LID work above.)

## [0.2.3] — 2026-04-20

### Added
- Language indicator on the recording pill: a small badge (e.g. `EN`, `ZH`) sits between the state icon and the "Recording…" text so the user can confirm which language the model will transcribe in before speaking. When the language setting is `Auto`, the badge gets a trailing middle dot (e.g. `EN·`, `ZH·`) to signal that the value came from the active macOS keyboard input source rather than a fixed Settings choice.
- Cancel button on the recording pill (`xmark.circle.fill`). Clicking goes through the same `.cancelRecording` path as the Esc shortcut.

### Fixed
- Esc-to-cancel-recording now works reliably across macOS versions. The previous implementation used `NSEvent.addGlobalMonitorForEvents(matching: .keyDown)`, which silently fails to deliver events on some installs while the `flagsChanged` monitor keeps working — so right-cmd-to-record worked but Esc didn't. Replaced with a Carbon `RegisterEventHotKey` registration (via the existing `HotKey` package) that's installed when recording starts and torn down when it ends. Side effect: Esc is exclusively grabbed by Murmur during a recording.

## [0.2.2] — 2026-04-19

### Added
- FU-07: download stall timeout — if the download makes no byte progress for 90 s the app cancels the subprocess and surfaces a critical `.downloadStalled` NSAlert ("Download stopped making progress") so the user can retry after a network hiccup
- FU-03: subprocess-lifecycle integration tests for `cancelDownload` — real `Process` injection via `__testing_injectDownloadProcess`, covers SIGTERM→SIGKILL escalation, partial-file cleanup, cancel→redownload race
- Test-only `__testing_setModelDirectory(_:for:)` seam redirects model file ops to a temp dir so integration tests can't delete a developer's real installed model

### Fixed
- FU-10: 9 `V3AXSelectReplaceTests` that silently failed on any machine without a focused text field now skip with an actionable message instead of failing CI
- FU-09: `actions/checkout` bumped to `@v5` for Node-24 compatibility (GitHub deprecation)
- FU-11: `CFBundleShortVersionString` in `Info.plist` kept in sync with shipped version

## [0.2.1] — 2026-04-19

### Fixed
- B3: onboarding UI didn't refresh when model download completed
- B4: `isModelDownloaded` returned true mid-download before files were complete
- Backend switch during active download silently torn down the running subprocess (C3); `activeBackend` is now gated by `setActiveBackend(_:)`
- `cancelDownload()` was a no-op — `downloadTask` was declared but never assigned (H4)
- `Process.terminate()` sent SIGTERM without waiting; now escalates to SIGKILL after 2s (C6)
- Cancel→redownload race where the cleanup Task deleted files the new download was writing (C8)
- Termination-handler race in `download()`: handler now attached before `run()` with defensive post-run check
- Monitor task overwrote `.ready` with a stale `.downloading` write after the subprocess exited
- V1 pill lagged 1.5 s behind text insertion because `injectViaClipboard` blocked on clipboard restoration; restore is now a detached Task
- Critical errors (model missing, disk full) now surface as NSAlert with clear copy instead of a truncated pill
- Pre-check on startRecording catches missing-model case before wasted audio capture

### Added
- FU-04 manifest verification: `manifest.json` (SHA-256 + size per file) written after every successful download; hot-path checks (size only) gate `isModelDownloaded`; `verify()` re-hashes on demand; one-time migration generates the manifest for existing on-disk models
- Engine row disabled during active download with "Locked during download" caption + hover tooltip (Settings and onboarding)
- Cancel confirmation dialog above 100 MB ("You've downloaded N MB — cancelling will discard it")
- `MurmurError.Severity` + `shortMessage` + `alertTitle` taxonomy for consistent error presentation
- Every error state transition logged via `os_log` (subsystem `com.murmur.app`, category `coordinator`) for post-hoc diagnosis

### Changed
- Download progress label no longer shows misleading "Finalizing" mid-transfer
- Progress size tracking scoped to the model directory only (previously conflated with unrelated `~/.cache/huggingface` data)
- Pill for `.undoable` state simplified to "Inserted" — removed the transcribed-text preview and "⌘Z to undo" hint (Cmd+Z still works)
- Audio feedback reduced to just two sounds: Tink on record start (system event: mic is live) and Basso on error (system event: failure). Stop/cancel/success chimes removed — the pill and visible text insertion already confirm those user-initiated or visible events. All sounds at 0.18 volume.
- "Cancel" → "Cancel Download" copy unified across Settings and onboarding

## [0.2.0] — 2026-04-13

### Added
- V3 streaming voice input: real-time transcription with live text injection
- Native ONNX transcription backend (pure Swift, no Python dependency)
- Pure Swift MelSpectrogramExtractor replacing ONNX mel_extractor dependency
- 48 QA tests for V3 streaming: edge cases, state machine, focus guard, blocklist
- V2 audio transcription: record, upload, and transcribe long audio locally
- Language picker on upload/recording confirm views before transcription
- "Undo after transcription" toggle in Settings (off by default)

### Fixed
- Microphone permission: request OS dialog on first use instead of showing error
- CI release build: sign with entitlements, run Float16 patch before build
- Streaming coordinator not resetting to idle after session (second recording broken)
- Hotkey unresponsive for 5s after transcription (undoable state blocked new recordings)
- Streaming path missing undo auto-recovery timer (stuck in undoable forever)
- Audio transcription language hardcoded to English when set to auto-detect
- Right Command hotkey missed when Murmur is focused
- 15 pre-existing test failures
- transcribe.py deployment: auto-sync source script to App Support on launch
- Audio transcription showing 0:00 duration in sidebar
- V3 streaming: post-inject cursor check and waitForStreamingDone backstop timeout
- V3 UX: replaced debug chunk count with "Listening...", show undo hint after refinement
- SPM build: guard #Preview macro with canImport(PreviewsMacros)

### Improved
- CPU/focus notifications, streaming indicator, accessibility deduplication
- Removed mel_extractor.onnx dependency — fully native mel spectrogram pipeline

## [0.1.0] — 2026-03-28

### Added
- Initial release: local voice input for macOS using Cohere Transcribe
- Onboarding flow with model download, HuggingFace login, accessibility setup
- Menu bar UI with pill overlay for transcription status
- Multi-backend support (ONNX / HuggingFace / Whisper)
- Auto language detection from active input method
- Transcription history sidebar
- Right Command hotkey trigger
- DMG installer with drag-to-install
- GitHub Actions release workflow

### Fixed
- Model hallucination (garbage repetitive output) on HuggingFace backend
- ONNX crash: import torch before onnxruntime, CoreML, OMP threading
- Pill crash from NSHostingView automatic window sizing
- Download progress stuck at 68%, speed display showing 0 B/s
- VAD threshold too high (-40dB → -60dB)
- Various hotkey capture and settings window issues
