import 'package:get_it/get_it.dart';
import 'package:scanner_app/core/storage/temp_file_manager.dart';
import 'package:scanner_app/features/document_processing/data/repositories/document_processing_repository_impl.dart';
import 'package:scanner_app/features/document_processing/data/services/opencv_processor_service.dart';
import 'package:scanner_app/features/document_processing/domain/repositories/document_processing_repository.dart';
import 'package:scanner_app/features/document_processing/domain/usecases/process_document_page_usecase.dart';
import 'package:scanner_app/features/document_processing/presentation/cubit/processing_cubit.dart';
import 'package:scanner_app/features/export/data/repositories/export_repository_impl.dart';
import 'package:scanner_app/features/export/data/services/device_storage_service.dart';
import 'package:scanner_app/features/export/data/services/pdf_generator_service.dart';
import 'package:scanner_app/features/export/domain/repositories/export_repository.dart';
import 'package:scanner_app/features/export/domain/usecases/export_document_usecase.dart';
import 'package:scanner_app/features/export/domain/usecases/share_document_usecase.dart';
import 'package:scanner_app/features/export/presentation/cubit/session_cubit.dart';
import 'package:scanner_app/features/scanner/data/datasources/edge_detector_datasource.dart';
import 'package:scanner_app/features/scanner/data/repositories/scanner_repository_impl.dart';
import 'package:scanner_app/features/scanner/data/services/neural_document_scanner_service.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';
import 'package:scanner_app/features/scanner/domain/repositories/scanner_repository.dart';
import 'package:scanner_app/features/scanner/domain/usecases/detect_document_edges_usecase.dart';
import 'package:scanner_app/features/scanner/presentation/cubit/camera_cubit.dart';

final sl = GetIt.instance;

/// Registra todas as dependencias do aplicativo (Core, Scanner, Processing e Export).
Future<void> initDependencies() async {
  // Core
  sl.registerLazySingleton<TempFileManager>(TempFileManager.new);

  // Feature: Scanner (Etapa 1)
  sl.registerLazySingleton<NeuralDocumentScannerService>(
    NeuralDocumentScannerService.new,
  );
  sl.registerLazySingleton<EdgeDetectorDataSource>(EdgeDetectorDataSource.new);
  sl.registerLazySingleton<ScannerRepository>(
    () => ScannerRepositoryImpl(sl<EdgeDetectorDataSource>()),
  );
  sl.registerLazySingleton<DetectDocumentEdgesUseCase>(
    () => DetectDocumentEdgesUseCase(sl<ScannerRepository>()),
  );
  sl.registerFactory<CameraCubit>(
    () => CameraCubit(
      detectEdgesUseCase: sl<DetectDocumentEdgesUseCase>(),
      tempFileManager: sl<TempFileManager>(),
    ),
  );

  // Feature: Document Processing (Etapa 2)
  sl.registerLazySingleton<OpenCvProcessorService>(OpenCvProcessorService.new);
  sl.registerLazySingleton<DocumentProcessingRepository>(
    () => DocumentProcessingRepositoryImpl(
      processorService: sl<OpenCvProcessorService>(),
      tempFileManager: sl<TempFileManager>(),
    ),
  );
  sl.registerLazySingleton<ProcessDocumentPageUseCase>(
    () => ProcessDocumentPageUseCase(sl<DocumentProcessingRepository>()),
  );
  sl.registerFactoryParam<ProcessingCubit, ScannedPage, void>(
    (page, _) => ProcessingCubit(
      initialPage: page,
      processPageUseCase: sl<ProcessDocumentPageUseCase>(),
      tempFileManager: sl<TempFileManager>(),
    ),
  );

  // Feature: Export (Etapa 3)
  sl.registerLazySingleton<PdfGeneratorService>(PdfGeneratorService.new);
  sl.registerLazySingleton<DeviceStorageService>(DeviceStorageService.new);
  sl.registerLazySingleton<ExportRepository>(
    () => ExportRepositoryImpl(
      pdfGeneratorService: sl<PdfGeneratorService>(),
      deviceStorageService: sl<DeviceStorageService>(),
    ),
  );
  sl.registerLazySingleton<ExportDocumentUseCase>(
    () => ExportDocumentUseCase(sl<ExportRepository>()),
  );
  sl.registerLazySingleton<ShareDocumentUseCase>(
    () => ShareDocumentUseCase(sl<ExportRepository>()),
  );
  sl.registerFactory<SessionCubit>(
    () => SessionCubit(
      exportDocumentUseCase: sl<ExportDocumentUseCase>(),
      shareDocumentUseCase: sl<ShareDocumentUseCase>(),
      detectEdgesUseCase: sl<DetectDocumentEdgesUseCase>(),
      processPageUseCase: sl<ProcessDocumentPageUseCase>(),
      tempFileManager: sl<TempFileManager>(),
    ),
  );
}
