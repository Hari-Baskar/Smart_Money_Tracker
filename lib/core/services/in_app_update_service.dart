import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:in_app_update/in_app_update.dart';

class InAppUpdateService {
  InAppUpdateService._();
  static final InAppUpdateService instance = InAppUpdateService._();

  bool _isChecking = false;
  bool _userDismissedInThisSession = false;
  StreamSubscription<InstallStatus>? _installSubscription;

  /// Number of days after which an available update becomes mandatory (Force Update).
  static const int forceUpdateStalenessDays = 1;

  /// Check for Google Play Store updates and trigger the appropriate in-app update flow.
  /// Set [isResume] to true when called from app lifecycle resume to avoid re-triggering dialogs.
  Future<void> checkForUpdate({
    BuildContext? context,
    bool isResume = false,
  }) async {
    // In-app updates are exclusive to Android on Google Play
    if (kIsWeb || !Platform.isAndroid) return;
    if (_isChecking) return;

    _isChecking = true;
    try {
      final updateInfo = await InAppUpdate.checkForUpdate();

      // Check if an update has already finished downloading in the background -> instantly apply and restart
      if (updateInfo.installStatus == InstallStatus.downloaded) {
        await _completeUpdate();
        return;
      }

      // If an update is in progress (e.g. user resumed app during immediate update)
      if (updateInfo.updateAvailability ==
          UpdateAvailability.developerTriggeredUpdateInProgress) {
        if (updateInfo.immediateUpdateAllowed) {
          await InAppUpdate.performImmediateUpdate();
        }
        return;
      }

      // On app resume, only handle downloaded or in-progress updates.
      // Do NOT re-prompt the flexible update dialog just because the user resumed the app.
      if (isResume) return;

      if (updateInfo.updateAvailability == UpdateAvailability.updateAvailable) {
        // Staleness days: how many days since Google Play detected this update on the user's device.
        final stalenessDays = updateInfo.clientVersionStalenessDays ?? 0;
        final isMandatory =
            stalenessDays >= forceUpdateStalenessDays ||
            updateInfo.updatePriority >= 4;

        if (isMandatory) {
          // Force / Immediate update (full-screen blocking modal)
          if (updateInfo.immediateUpdateAllowed) {
            await InAppUpdate.performImmediateUpdate();
          } else if (updateInfo.flexibleUpdateAllowed &&
              !_userDismissedInThisSession) {
            await _startFlexibleUpdate();
          }
        } else {
          // Natural / Flexible update (optional, background download)
          // If the user already cancelled/dismissed the update in this session, don't bother them again.
          if (_userDismissedInThisSession) return;

          if (updateInfo.flexibleUpdateAllowed) {
            await _startFlexibleUpdate();
          } else if (updateInfo.immediateUpdateAllowed) {
            await InAppUpdate.performImmediateUpdate();
          }
        }
      }
    } catch (e) {
      // In-app updates only work when installed from Google Play.
      // Sideloaded / debug builds throw Install Error (-10) or API not available, which is safely caught.
      debugPrint('InAppUpdate check info/error: $e');
    } finally {
      _isChecking = false;
    }
  }

  Future<void> _startFlexibleUpdate() async {
    _subscribeToInstallStatus();
    try {
      final result = await InAppUpdate.startFlexibleUpdate();
      if (result == AppUpdateResult.success) {
        await _completeUpdate();
      } else if (result == AppUpdateResult.userDeniedUpdate) {
        // User clicked cancel or dismissed the Google Play modal
        _userDismissedInThisSession = true;
        debugPrint('User dismissed flexible update for this session.');
      }
    } catch (e) {
      debugPrint('Error starting flexible update: $e');
    }
  }

  void _subscribeToInstallStatus() {
    _installSubscription?.cancel();
    try {
      _installSubscription = InAppUpdate.installUpdateListener.listen((status) {
        if (status == InstallStatus.downloaded) {
          _completeUpdate();
        }
      });
    } catch (e) {
      debugPrint('Error listening to installUpdateListener: $e');
    }
  }

  Future<void> _completeUpdate() async {
    try {
      await InAppUpdate.completeFlexibleUpdate();
    } catch (e) {
      debugPrint('Error completing flexible update (instant restart): $e');
    }
  }

  void dispose() {
    _installSubscription?.cancel();
    _installSubscription = null;
  }
}
