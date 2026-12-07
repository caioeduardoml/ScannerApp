# ScannerApp

Aplicativo Flutter focado em Android para escaneamento multipagina, correcao de perspectiva, limpeza neural e otimizacao de documentos com **Google ML Kit** e **OpenCV**, rodando 100% no dispositivo.

---

## Principais Funcionalidades

- **Scanner Neural (Google ML Kit Document Scanner)**
  - Deteccao semantica da folha inteira (inclusive sobre mesas claras e documentos com tabelas/diagramas).
  - Auto-rotacao, correcao de curvatura (*dewarping*) e limpeza neural de texto e fundo via Google Play Services.
  - Suporte a escaneamento multipagina e importacao pela galeria, com fallback automatico para a camera manual caso indisponivel.
- **Camera Manual com Ajuste de Bordas**
  - Preview em tempo real com foco e exposicao por toque, controle de flash (desligado, automatico, lanterna) e proporcao alinhada ao overlay.
  - Deteccao hibrida de bordas usando segmentacao de papel em **LAB/HSV** (separando folhas brancas de mesas bege/claras sem cair em tabelas internas), **Google ML Kit Object Detection** e fallback por **Canny**.
  - Tela de ajuste fino dos 4 vertices com validacao geometrica de area minima e convexidade.
- **Importacao Multipla da Galeria**
  - Selecao de quantas imagens quiser via Android Photo Picker (`image_picker`) com deteccao de bordas e otimizacao automatica em lote.
- **Pipeline de Processamento OpenCV (Fora da UI Thread)**
  - Execucao integral em `Isolate.run` com controle explicito de memoria nativa (`cv.Mat.dispose()`) e trafego por caminhos em disco para evitar *OutOfMemory*.
  - Estimativa de iluminacao em baixa resolucao (zero halos em grades de tabelas e cabecalhos) e *white-point* adaptativo por percentil.
  - Modos de filtro disponiveis:
    - **Melhoramento Pro**: alta resolucao (ate `3000px`, JPEG `95%`), upscale Lanczos4 controlado, analise adaptativa de desfoque (variancia do Laplaciano), filtragem bilateral, realce multi-escala de texto borrado e *white-point* adaptativo.
    - **Documento Nitido (P&B)**: limiarizacao adaptativa gaussiana de alta precisao.
    - **Colorido Limpo**: limpeza no canal de luminancia (LAB) preservando carimbos, assinaturas e graficos.
    - **Escala de Cinza**: tons de cinza limpos e equilibrados.
    - **Original Corrigido**: apenas recorte de perspectiva com nitidez sutil.
- **Revisao Multipagina e Exportacao**
  - Visualizacao com zoom (`InteractiveViewer`), edicao individual de filtro/rotacao, aplicacao de **Melhoramento Pro** em todas as paginas e remocao de paginas com limpeza de cache.
  - Exportacao em **PDF multipagina** (A4, Carta ou tamanho original da imagem), **JPG** ou **PNG** com controle de qualidade.
  - Salvamento local organizado, salvamento na Galeria Android via MediaStore (`gal`) e compartilhamento nativo (`share_plus` + `FileProvider`).

---

## Arquitetura

O projeto segue **Clean Architecture por feature** com gerenciamento de estado via `flutter_bloc` (Cubits) e injecao de dependencias via `get_it`:

```text
lib/
├── app.dart                                   # Orquestracao de navegacao entre etapas
├── main.dart                                  # Bootstrap, orientacao retrato e DI
├── core/
│   ├── di/injection_container.dart            # Registro de dependencias (GetIt)
│   ├── error/                                 # Excecoes e falhas de dominio
│   ├── storage/temp_file_manager.dart         # Gerenciamento e limpeza de cache temporario
│   └── theme/app_theme.dart                   # Tema escuro do aplicativo
└── features/
    ├── scanner/                               # Etapa 1: ML Kit Document Scanner, Camera e Ajuste de Bordas
    ├── document_processing/                   # Etapa 2: Pipeline OpenCV, Filtros e Cache de Variantes
    └── export/                                # Etapa 3: Sessao Multipagina, PDF/JPG/PNG, Galeria e Share
```

---

## Stack Tecnologica

- **Flutter / Dart**: SDK `>=3.4.0 <4.0.0`
- **Estado e DI**: `flutter_bloc`, `equatable`, `get_it`, `uuid`
- **Camera e Midia**: `camera`, `image_picker`, `permission_handler`
- **Visao Computacional**: `google_mlkit_document_scanner`, `google_mlkit_object_detection`, `opencv_dart`
- **Exportacao e Armazenamento**: `pdf`, `path_provider`, `path`, `gal`, `share_plus`
- **Testes**: `flutter_test`, `bloc_test`, `mocktail`

---

## Requisitos

- Flutter SDK instalado e configurado no `PATH`
- Android SDK (API 21+ como `minSdk`, `compileSdk` 36)
- JDK 17+ (compativel com Gradle 9 / AGP 9)
- Dispositivo Android fisico (recomendado para camera, ML Kit Document Scanner e testes reais de OpenCV)

---

## Como Executar

1. Instale as dependencias:
   ```bash
   flutter pub get
   ```

2. Liste os dispositivos conectados:
   ```bash
   flutter devices
   ```

3. Execute no dispositivo Android conectado:
   ```bash
   # Modo debug (com Hot Reload)
   flutter run -d <DEVICE_ID>

   # Modo release (desempenho real de camera e OpenCV)
   flutter run --release -d <DEVICE_ID>
   ```

---

## Geracao de APK (Release)

Para gerar APKs otimizados por arquitetura (recomendado, pois reduz drasticamente o tamanho devido aos binarios nativos do OpenCV):

```bash
flutter build apk --release --split-per-abi
```

Os arquivos serao gerados em `build/app/outputs/flutter-apk/`:
- `app-arm64-v8a-release.apk` (maioria dos celulares Android modernos)
- `app-armeabi-v7a-release.apk` (dispositivos Android 32-bit)
- `app-x86_64-release.apk` (emuladores / dispositivos x86_64)

Para gerar um APK universal unico:
```bash
flutter build apk --release
```

> Nota: `android/app/build.gradle.kts` utiliza `proguard-rules.pro` com `isMinifyEnabled = true` e `isShrinkResources = true`. Antes de publicar na Google Play Store, configure sua propria keystore de assinatura em `buildTypes.release` e gere um Android App Bundle (`flutter build appbundle --release`).

---

## Qualidade e Testes

Executar analise estatica:
```bash
flutter analyze
```

Executar a suite de testes unitarios, de Cubit e de widget:
```bash
flutter test
```
