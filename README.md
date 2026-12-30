# Cérebro Local

Organizador nativo de **áudios de WhatsApp, ideias rápidas e lembretes de voz** para iPhone — com **privacidade radical (100% no aparelho, 0 bytes enviados para a nuvem)**.

No Brasil, quase tudo acontece por áudio. O **Cérebro Local** transforma áudios longos recebidos no WhatsApp ou ideias faladas na rua em **resumos em tópicos clicáveis, tarefas priorizadas e eventos prontos para o Calendário do iOS**, usando os frameworks nativos da Apple.

---

## Principais Funcionalidades

- **Compartilhar direto do WhatsApp (Share Sheet Extension):** encaminhe qualquer áudio (`.opus`, `.ogg`, `.m4a`, `.mp3`, `.wav`) ou texto para o **Cérebro Local** via menu *Compartilhar* do iOS.
- **Captura instantânea no iPhone:**
  - **Botão de Ação (Action Button)** e **Siri / Atalhos** via `AppIntents`.
  - **Tela de Bloqueio e Central de Controle** via `ControlWidget` + Widgets (`.accessoryCircular`, `.accessoryRectangular`, `.systemSmall`, `.systemMedium`).
  - **Dynamic Island & Tela de Bloqueio ao vivo** via `ActivityKit` (Live Activity com cronômetro e prévia da transcrição).
- **Transcrição 100% local em Português (`pt-BR`):**
  - Motor principal com **`SpeechAnalyzer` + `SpeechTranscriber`** (iOS 26/27) com timestamps por frase.
  - Fallback automático com **chunking** para áudios longos no `SFSpeechRecognizer` offline.
  - Player integrado com controle de velocidade **`1x` / `1.5x` / `2x`** e timestamps clicáveis nos tópicos e na transcrição.
- **Resumo em Tópicos, Tarefas e Datas no Aparelho:**
  - **Apple Intelligence On-Device (`FoundationModels`):** geração estruturada com `@Generable` e `LanguageModelSession` rodando localmente.
  - **Fallback Offline em Português (`NaturalLanguage` + `NSDataDetector`):** funciona mesmo sem Apple Intelligence ou no Simulador, reconhecendo datas relativas brasileiras (*"amanhã às 15h"*, *"sexta-feira às 10:30"*, *"depois de amanhã"*), prioridades e verbos de ação.
- **Integração Nativa com iOS:**
  - Exportação em 1 toque (ou automática) para o **Calendário** e **Lembretes** (`EventKit`), com editor de data/hora (`DatePicker`) antes de salvar.
  - **Busca global no Spotlight (`CoreSpotlight`):** encontre qualquer áudio do WhatsApp pela busca nativa do iPhone.
  - **Exportação em Markdown** (pronto para Notas da Apple, Obsidian ou Notion) e limpeza seletiva de arquivos de áudio mantendo resumos e transcrições.

---

## Arquitetura do Projeto

| Pasta / Target | Responsabilidade |
| --- | --- |
| `AppleApp/` | App principal SwiftUI + SwiftData (`VoiceNote`, `ExtractedTask`, `ExtractedEvent`), serviços de áudio/IA/EventKit/Spotlight e App Shortcuts |
| `CerebroLocalShare/` | Share Sheet Extension para receber áudios e textos do WhatsApp |
| `CerebroLocalWidgets/` | `ControlWidget` (Tela de Bloqueio), Widgets de status e Live Activity da Dynamic Island |
| `Shared/` | App Group (`SharedInboxManager`, `WidgetSnapshotStore`), `StartVoiceCaptureIntent` e `RecordingActivityAttributes` |
| `AppleAppTests/` | Suíte de testes unitários em Swift Testing |
| `AppleAppUITests/` | Testes de interface com `XCUIAutomation` |

---

## Requisitos

- **Xcode 27+** (Swift / iOS 27 SDK)
- **iPhone com iOS 27.0+** (testado em iPhone 17 Pro e Simulador iPhone 18 Pro)

---

## Como Rodar Localmente

1. Clone o repositório:
   ```bash
   git clone https://github.com/sysbrz/cerebro-local.git
   cd cerebro-local
   ```

2. **(Opcional para rodar no iPhone físico)** Crie o arquivo `Signing.local.xcconfig` na raiz do projeto (ignorado pelo Git) com o seu Apple Team ID:
   ```xcconfig
   DEVELOPMENT_TEAM = SEU_TEAM_ID
   ```
   Ou selecione seu **Team** diretamente em *Signing & Capabilities* no Xcode nos targets `AppleApp`, `CerebroLocalShare` e `CerebroLocalWidgets`.

3. Abra `AppleApp.xcodeproj` no Xcode e pressione **`⌘R`**.
   - No **Simulador**, toque em **"Carregar Exemplos"** na tela inicial para testar o resumo em tópicos, extração de tarefas, datas, timestamps e exportação Markdown imediatamente.

---

## Privacidade

- **0 bytes enviados para servidores externos.**
- Sem analytics, sem CloudKit obrigatório, sem chaves de API de terceiros.
- Todo áudio, transcrição, resumo, índice Spotlight e banco SwiftData permanecem exclusivamente no iPhone do usuário.
