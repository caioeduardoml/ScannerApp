import 'package:equatable/equatable.dart';
import 'package:scanner_app/features/export/domain/entities/export_config.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';

/// Estado global da sessao de escaneamento multipagina e exportacao.
final class SessionState extends Equatable {
  const SessionState({
    required this.documentName,
    this.pages = const [],
    this.selectedIndex = 0,
    this.isExporting = false,
    this.isImporting = false,
    this.importCurrent = 0,
    this.importTotal = 0,
    this.proEnhanceEnabled = false,
    this.lastExportResult,
    this.statusMessage,
    this.errorMessage,
  });

  final String documentName;
  final List<ScannedPage> pages;
  final int selectedIndex;
  final bool isExporting;
  final bool isImporting;
  final int importCurrent;
  final int importTotal;
  final bool proEnhanceEnabled;
  final ExportResult? lastExportResult;
  final String? statusMessage;
  final String? errorMessage;

  bool get hasPages => pages.isNotEmpty;
  bool get isBusy => isExporting || isImporting;

  ScannedPage? get selectedPage {
    if (pages.isEmpty) return null;
    final safeIndex = selectedIndex.clamp(0, pages.length - 1);
    return pages[safeIndex];
  }

  SessionState copyWith({
    String? documentName,
    List<ScannedPage>? pages,
    int? selectedIndex,
    bool? isExporting,
    bool? isImporting,
    int? importCurrent,
    int? importTotal,
    bool? proEnhanceEnabled,
    ExportResult? lastExportResult,
    bool clearExportResult = false,
    String? statusMessage,
    bool clearStatus = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return SessionState(
      documentName: documentName ?? this.documentName,
      pages: pages ?? this.pages,
      selectedIndex: selectedIndex ?? this.selectedIndex,
      isExporting: isExporting ?? this.isExporting,
      isImporting: isImporting ?? this.isImporting,
      importCurrent: importCurrent ?? this.importCurrent,
      importTotal: importTotal ?? this.importTotal,
      proEnhanceEnabled: proEnhanceEnabled ?? this.proEnhanceEnabled,
      lastExportResult: clearExportResult
          ? null
          : (lastExportResult ?? this.lastExportResult),
      statusMessage: clearStatus ? null : (statusMessage ?? this.statusMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => [
        documentName,
        pages,
        selectedIndex,
        isExporting,
        isImporting,
        importCurrent,
        importTotal,
        proEnhanceEnabled,
        lastExportResult,
        statusMessage,
        errorMessage,
      ];
}
