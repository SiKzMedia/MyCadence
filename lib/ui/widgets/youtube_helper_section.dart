import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/l10n.dart';
import '../../services/error_log.dart';
import '../../services/youtube_service.dart';
import '../../state/youtube_controller.dart';
import 'controls.dart';

/// Settings card that shows the state of the YouTube helper and updates it.
class YoutubeHelperSection extends StatefulWidget {
  const YoutubeHelperSection({super.key});

  @override
  State<YoutubeHelperSection> createState() => _YoutubeHelperSectionState();
}

class _YoutubeHelperSectionState extends State<YoutubeHelperSection> {
  YoutubeProvider? _provider;
  bool _resolved = false;
  YoutubeHelperInfo? _info;
  bool _loading = false;
  bool _updating = false;
  String? _message;
  bool _messageIsError = false;

  bool get _canManage => _provider?.canManageHelper ?? false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_resolved) return;
    _resolved = true;
    try {
      _provider = Provider.of<YoutubeController>(
        context,
        listen: false,
      ).provider;
    } catch (_) {
      _provider = null;
    }
    if (_canManage) unawaited(_loadInfo());
  }

  Future<void> _loadInfo() async {
    final provider = _provider;
    if (provider == null || !provider.canManageHelper) return;
    if (mounted) setState(() => _loading = true);
    YoutubeHelperInfo? info;
    try {
      info = await provider.helperInfo();
    } catch (error) {
      info = null;
      ErrorLog.instance.add(
        ErrorLogCategory.youtube,
        tr(
          'The YouTube helper status could not be read',
          'Der YouTube-Helfer-Status konnte nicht gelesen werden',
        ),
        error: error,
      );
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (info != null) _info = info;
    });
  }

  Future<void> _update() async {
    final provider = _provider;
    if (provider == null || !provider.canManageHelper || _updating) return;
    setState(() {
      _updating = true;
      _message = null;
    });
    YoutubeHelperUpdate result;
    Object? failure;
    try {
      result = await provider.updateHelper();
    } catch (error) {
      failure = error;
      result = YoutubeHelperUpdate(
        ok: false,
        message: tr(
          'The YouTube helper could not be updated.',
          'Der YouTube-Helfer konnte nicht aktualisiert werden.',
        ),
      );
    }
    if (!result.ok) {
      ErrorLog.instance.add(
        ErrorLogCategory.youtube,
        tr(
          'The YouTube helper could not be updated',
          'Der YouTube-Helfer konnte nicht aktualisiert werden',
        ),
        error: failure ?? result.message,
      );
    }
    if (!mounted) return;
    setState(() {
      _updating = false;
      _message = result.message;
      _messageIsError = !result.ok;
    });
    await _loadInfo();
  }

  String _statusText() {
    if (_updating) return tr('Updating helper…', 'Helfer wird aktualisiert …');
    final info = _info;
    if (info == null) {
      return _loading
          ? tr('Reading helper status…', 'Helfer-Status wird gelesen …')
          : tr(
              'Helper status is not available right now.',
              'Helfer-Status ist gerade nicht verfügbar.',
            );
    }
    if (!info.ready) {
      return tr(
        'The helper is loaded on the first play.',
        'Helfer wird beim ersten Abspielen geladen.',
      );
    }
    final version = info.version;
    final checked = info.lastChecked;
    final base = version == null
        ? tr('Helper ready.', 'Helfer bereit.')
        : tr(
            'Helper ready · version $version',
            'Helfer bereit · Version $version',
          );
    if (checked == null) return base;
    return tr(
      '$base · last checked on ${_formatDate(checked)}',
      '$base · zuletzt geprüft am ${_formatDate(checked)}',
    );
  }

  String _formatDate(DateTime value) {
    final day = value.day.toString().padLeft(2, '0');
    final month = value.month.toString().padLeft(2, '0');
    return tr(
      '${value.month}/${value.day}/${value.year}',
      '$day.$month.${value.year}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final busy = _loading || _updating;
    final ready = _info?.ready ?? false;
    // The yt-dlp helper exists on Windows only; Android can search, not play.
    final android = Platform.isAndroid;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.lineSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Text(
            'YouTube',
            style: TextStyle(
              fontFamily: AppText.family,
              fontSize: 14,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.1,
              color: AppColors.text,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            tr(
              'Search YouTube, paste links and play them right in MyCadence.',
              'In YouTube suchen, Links einfügen und direkt in MyCadence abspielen.',
            ),
            style: const TextStyle(
              fontFamily: AppText.family,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.accent.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.ondemand_video_rounded,
                  size: 19,
                  color: AppColors.accent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  android
                      ? tr(
                          'The YouTube page uses the public YouTube page and needs internet, but no account. MyCadence plays videos in the embedded YouTube player; it needs the network connection and no helper. Equalizer and gapless playback apply to local tracks only.',
                          'Die Seite YouTube nutzt die öffentliche YouTube-Seite und braucht Internet, aber kein Konto. MyCadence spielt Videos im eingebetteten YouTube-Player ab; er braucht die Netzwerkverbindung und braucht keinen Helfer. Equalizer und lückenlose Wiedergabe gelten nur für lokale Titel.',
                        )
                      : tr(
                          'The YouTube page uses the public YouTube page and needs internet, but no account. For the audio track, MyCadence downloads the yt-dlp helper once and keeps it up to date. Tracks you start there also appear under “Recently played”.',
                          'Die Seite YouTube nutzt die öffentliche YouTube-Seite und braucht Internet, aber kein Konto. Für die Audiospur lädt MyCadence einmalig den Helfer yt-dlp herunter und hält ihn selbst aktuell. Titel, die du dort startest, erscheinen auch unter „Zuletzt gespielt“.',
                        ),
                  style: AppText.small.copyWith(height: 1.45),
                ),
              ),
            ],
          ),
          if (_canManage) ...<Widget>[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
              decoration: BoxDecoration(
                color: AppColors.surface.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.lineSoft),
              ),
              child: Row(
                children: <Widget>[
                  if (busy) ...<Widget>[
                    SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.accent,
                      ),
                    ),
                    const SizedBox(width: 9),
                  ] else ...<Widget>[
                    Icon(
                      ready
                          ? Icons.check_circle_outline_rounded
                          : Icons.download_rounded,
                      size: 17,
                      color: AppColors.muted,
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      _statusText(),
                      style: AppText.small.copyWith(color: AppColors.textDim),
                    ),
                  ),
                  const SizedBox(width: 8),
                  PillButton(
                    label: _updating
                        ? tr('Working…', 'Läuft …')
                        : tr('Update now', 'Jetzt aktualisieren'),
                    icon: Icons.refresh_rounded,
                    dense: true,
                    primary: false,
                    onPressed: busy ? null : () => unawaited(_update()),
                  ),
                ],
              ),
            ),
            if (_message != null) ...<Widget>[
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      _messageIsError
                          ? Icons.error_outline_rounded
                          : Icons.info_outline_rounded,
                      size: 15,
                      color: _messageIsError
                          ? AppColors.danger
                          : AppColors.accent,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _message!,
                      style: AppText.small.copyWith(
                        fontSize: 11.5,
                        color: _messageIsError
                            ? AppColors.danger
                            : AppColors.textDim,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}
