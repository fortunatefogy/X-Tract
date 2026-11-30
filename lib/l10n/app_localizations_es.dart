// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppLocalizationsEs extends AppLocalizations {
  AppLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String get appTitle => 'Linky';

  @override
  String get tabHome => 'Inicio';

  @override
  String get tabDownloads => 'Descargas';

  @override
  String get tabLibrary => 'Biblioteca';

  @override
  String get tabSettings => 'Ajustes';

  @override
  String get checkForUpdates => 'Buscar actualizaciones';

  @override
  String get checkForUpdatesSubtitle =>
      'Comparar con la última versión de GitHub';

  @override
  String upToDate(String version) {
    return 'Linky está actualizado ($version).';
  }

  @override
  String updateAvailableTitle(String version) {
    return 'Linky $version está disponible';
  }

  @override
  String get later => 'Más tarde';

  @override
  String get copyLink => 'Copiar enlace';

  @override
  String get releaseLinkCopied =>
      'Enlace de la versión copiado al portapapeles.';

  @override
  String get updateCheckFailed =>
      'No se pudieron buscar actualizaciones ahora.';

  @override
  String get language => 'Idioma';

  @override
  String get languageSubtitle => 'Elige el idioma de la app';

  @override
  String get languageSystem => 'Sistema';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageSpanish => 'Español';

  @override
  String get homeWelcome => 'bienvenido de nuevo';

  @override
  String get homeFindMedia => 'Encuentra cualquier contenido';

  @override
  String get homePlaylist => 'Lista de reproducción';

  @override
  String get homeBookmarks => 'Marcadores';

  @override
  String get homeIncognito => 'Incógnito';

  @override
  String get heroLabel => 'ESCANEO INTELIGENTE';

  @override
  String get heroTitle => 'Pega. Detecta. Descarga.';

  @override
  String get heroHint => 'Pega una página o enlace de contenido';

  @override
  String get heroPaste => 'Pegar';

  @override
  String get heroFindMedia => 'Buscar contenido';

  @override
  String get heroLooking => 'Buscando contenido.';

  @override
  String get downloadsTitle => 'Descargas';

  @override
  String get downloadsSearch => 'Buscar descargas';

  @override
  String get downloadsEmptyTitle => 'No hay descargas activas';

  @override
  String get downloadsEmptyMessage =>
      'Envía contenido desde Inicio. Los archivos terminados se guardan en tu Biblioteca.';

  @override
  String get downloadsPauseAll => 'Pausar todo';

  @override
  String get downloadsResumeAll => 'Reanudar todo';

  @override
  String get downloadsRetryAll => 'Reintentar fallidas';

  @override
  String get downloadsClearFinished => 'Borrar terminadas';

  @override
  String get libraryTitle => 'Biblioteca';

  @override
  String get librarySubtitle =>
      'Tu contenido guardado, disponible sin conexión.';

  @override
  String get librarySearch => 'Buscar tus archivos';

  @override
  String get libraryGroup => 'Agrupar';

  @override
  String get libraryGroupNone => 'Ninguno';

  @override
  String get libraryGroupType => 'Tipo';

  @override
  String get libraryGroupSite => 'Sitio';

  @override
  String get libraryGroupPlaylist => 'Lista';

  @override
  String get libraryFolders => 'Carpetas';

  @override
  String get settingsTitle => 'Ajustes';

  @override
  String get settingsSubtitle =>
      'Configura cómo Linky encuentra y guarda contenido.';

  @override
  String get settingsAppearance => 'Apariencia';

  @override
  String get settingsNavigation => 'Navegación';

  @override
  String get settingsSecurity => 'Seguridad';

  @override
  String get settingsBrowser => 'Navegador';

  @override
  String get settingsDownloads => 'Descargas';

  @override
  String get settingsAutomation => 'Automatización';

  @override
  String get settingsPostProcessing => 'Posprocesado';

  @override
  String get settingsDetection => 'Detección';

  @override
  String get settingsSupportedSites => 'Sitios compatibles';

  @override
  String get settingsSuggestions => 'Sugerencias';

  @override
  String get settingsAdBlock => 'Bloqueador de anuncios';

  @override
  String get settingsProxyDns => 'Proxy y DNS';

  @override
  String get settingsBackup => 'Copia de seguridad';

  @override
  String get settingsPrivacy => 'Privacidad';

  @override
  String get settingsUpdates => 'Actualizaciones';

  @override
  String get settingsTheme => 'Tema';

  @override
  String get settingsLight => 'Claro';

  @override
  String get settingsDark => 'Oscuro';

  @override
  String get settingsSystem => 'Sistema';

  @override
  String get settingsAccent => 'Color de acento';

  @override
  String get navShowDownloads => 'Mostrar pestaña Descargas';

  @override
  String get navShowLibrary => 'Mostrar pestaña Biblioteca';

  @override
  String get navShowSettings => 'Mostrar pestaña Ajustes';

  @override
  String get navHideShort => 'Ocúltala para acortar la barra';

  @override
  String get navHomeAlways => 'Inicio siempre permanece visible';

  @override
  String get securityFingerprint => 'Bloqueo con huella';

  @override
  String get securityLibrary => 'Bloqueo de Biblioteca';

  @override
  String get browserSearchEngine => 'Motor de búsqueda';

  @override
  String get browserOnlyPlaying => 'Mostrar solo el video en reproducción';

  @override
  String get browserFilterJunk => 'Filtrar contenido basura';

  @override
  String get browserRedirects => 'Preguntar antes de redirecciones';

  @override
  String get browserPopups => 'Bloquear ventanas emergentes y anuncios';

  @override
  String get browserCopiedLinks => 'Ofrecer enlaces copiados';

  @override
  String get browserDesktopMode => 'Modo escritorio en pestañas nuevas';

  @override
  String get downloadsActivePreset => 'Preajuste activo';

  @override
  String get downloadsSiteRules => 'Reglas por sitio';

  @override
  String get downloadsSaveLocation => 'Ubicación de guardado';

  @override
  String get downloadsParallel => 'Descargas paralelas';

  @override
  String get downloadsConnections => 'Conexiones paralelas';

  @override
  String get downloadsAutoFolders => 'Carpetas automáticas';

  @override
  String get downloadsFormatSorting => 'Orden de formatos';

  @override
  String get downloadsPublicCopy => 'Copiar a Descargas públicas';

  @override
  String get downloadsOpenFolder => 'Abrir carpeta de descargas';

  @override
  String get downloadsClearTemp => 'Borrar archivos temporales';

  @override
  String get downloadsMoveExisting => 'Mover descargas existentes';

  @override
  String get engineExtractor => 'Motor de extracción';

  @override
  String get engineStatus => 'Estado del motor';

  @override
  String get engineUpdateChannel => 'Canal de actualizaciones';

  @override
  String get engineAutoCheck => 'Buscar actualizaciones automáticamente';

  @override
  String get automationObservers => 'Observadores';

  @override
  String get automationCloud => 'Subida a la nube';

  @override
  String get automationUpload => 'Subir descargas completadas';

  @override
  String get postRemux => 'Remux de videos a MP4';

  @override
  String get postFastStart => 'Inicio rápido de MP4';

  @override
  String get postSponsorBlock => 'Saltar SponsorBlock en el reproductor';

  @override
  String get postEmbedTags => 'Incrustar etiquetas y carátula';

  @override
  String get postRepair => 'Reparar FLV y contenedores de streaming';

  @override
  String get postAudioOnly => 'Guardar solo audio (M4A)';

  @override
  String get detectVideos => 'Detectar videos';

  @override
  String get detectImages => 'Detectar imágenes';

  @override
  String get detectAudio => 'Detectar audio';

  @override
  String get detectDocuments => 'Detectar documentos';

  @override
  String get detectIgnoreSmall => 'Ignorar contenido pequeño';

  @override
  String get detectGalleryMin => 'Resolución mínima de galería';

  @override
  String get detectGalleryCap => 'Límite de imágenes de galería';

  @override
  String get sitesOnlySupported => 'Usar solo la lista de sitios compatibles';

  @override
  String get sitesRemoteList => 'URL de lista remota';

  @override
  String get sitesUpdateList => 'Actualizar lista remota';

  @override
  String get suggestionsRemote => 'URL de sugerencias remotas';

  @override
  String get suggestionsUpdate => 'Actualizar sugerencias';

  @override
  String get backupExport => 'Exportar copia de seguridad';

  @override
  String get backupRestore => 'Restaurar copia de seguridad';

  @override
  String get privacyIncognito => 'Modo incógnito';

  @override
  String get privacyClearArchive => 'Borrar archivo de descargas';

  @override
  String get privacyCookies => 'Cookies';

  @override
  String get privacyFailedLinks => 'Enlaces fallidos';

  @override
  String get privacyDetectionLogs => 'Registros de detección';

  @override
  String get updatesCheck => 'Buscar actualizaciones';

  @override
  String get downloadsQueueTools => 'Herramientas de cola';

  @override
  String get downloadsMove => 'Mover descargas';

  @override
  String get downloadsExportQueue => 'Exportar cola';

  @override
  String get downloadsCopyHistory => 'Copiar historial de descargas';

  @override
  String get downloadsImportQueue => 'Importar cola';

  @override
  String get downloadsImportHistory => 'Importar historial de descargas';

  @override
  String get downloadsClearTitle => '¿Borrar descargas terminadas?';

  @override
  String get downloadsClearMessage =>
      'Las entradas completadas y fallidas se quitarán de esta lista. Los archivos guardados no se borran.';

  @override
  String get downloadsClearConfirm => 'Borrar';

  @override
  String get commonCancel => 'Cancelar';
}
