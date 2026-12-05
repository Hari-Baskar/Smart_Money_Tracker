import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:smart_money_tracker/core/common/widgets/banner_ad_widget.dart';
import 'package:smart_money_tracker/core/common/widgets/primary_button.dart';
import 'package:smart_money_tracker/core/constants/app_colors.dart';
import 'package:smart_money_tracker/core/constants/app_sizes.dart';
import 'package:smart_money_tracker/core/services/analytics_service.dart';
import 'package:smart_money_tracker/core/theme/app_text_styles.dart';
import 'package:smart_money_tracker/core/utils/app_toast.dart';
import 'package:url_launcher/url_launcher.dart';

class ReportBugScreen extends StatefulWidget {
  const ReportBugScreen({super.key});

  @override
  State<ReportBugScreen> createState() => _ReportBugScreenState();
}

class _ReportBugScreenState extends State<ReportBugScreen> {
  static const String _supportEmail = 'hbpraveen311@gmail.com';

  final _textController = TextEditingController();
  bool _isSending = false;

  @override
  void initState() {
    super.initState();
    AnalyticsService.logScreenView('ReportBugScreen');
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  Future<void> _sendBugReport() async {
    final text = _textController.text.trim();
    if (text.isEmpty) {
      AppToast.show(context, 'Please enter your bug or issue', isError: true);
      return;
    }
    if (_isSending) return;

    setState(() => _isSending = true);
    FocusScope.of(context).unfocus();

    String versionInfo = 'Unknown';
    try {
      final info = await PackageInfo.fromPlatform();
      versionInfo = 'v${info.version} (${info.buildNumber})';
    } catch (_) {}

    final user = FirebaseAuth.instance.currentUser;
    final bodyBuffer = StringBuffer()
      ..writeln('Bug Description:')
      ..writeln(text)
      ..writeln()
      ..writeln('---')
      ..writeln('App: Finzo $versionInfo')
      ..writeln(
        'Platform: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      )
      ..writeln('Time: ${DateTime.now().toLocal()}');

    if (user?.uid != null) {
      bodyBuffer.writeln('User ID: ${user!.uid}');
    }

    final subject = '[Finzo] Bug Report ($versionInfo)';
    final body = bodyBuffer.toString();

    try {
      AnalyticsService.logEvent('report_bug_mail');

      final mailUri = Uri(
        scheme: 'mailto',
        path: _supportEmail,
        query:
            'subject=${Uri.encodeComponent(subject)}&body=${Uri.encodeComponent(body)}',
      );

      final launched = await launchUrl(
        mailUri,
        mode: LaunchMode.externalApplication,
      );

      if (launched) {
        if (mounted) {
          Navigator.pop(context);
          AppToast.show(context, 'Opening email app to send bug report...');
        }
        return;
      }
    } catch (e) {
      debugPrint('Error launching mail app: $e');
    } finally {
      if (mounted) {
        setState(() => _isSending = false);
      }
    }

    // Fallback: Copy to clipboard if no email client is found
    await Clipboard.setData(
      ClipboardData(text: 'To: $_supportEmail\nSubject: $subject\n\n$body'),
    );

    if (mounted) {
      AppToast.show(
        context,
        'Bug report copied to clipboard! Please send to $_supportEmail',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final headingColor = AppColors.getText(context);
    final surfaceColor = AppColors.getSurface(context);
    final borderColor = isDark
        ? const Color(0xFF383838)
        : const Color(0xFFE2E8F0);

    return Scaffold(
      backgroundColor: AppColors.getBackground(context),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_rounded,
            color: headingColor,
            size: AppSizes.r20,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text('Report a Bug', style: AppTextStyles.subHeading(context)),
        centerTitle: true,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: AppSizes.w20,
            vertical: AppSizes.h16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Strictly one clean text box (initially 4 lines)
              TextField(
                controller: _textController,
                minLines: 4,
                maxLines: null,
                textCapitalization: TextCapitalization.sentences,
                textAlignVertical: TextAlignVertical.top,
                style: AppTextStyles.body(context).copyWith(
                  color: headingColor,
                  height: 1.5,
                ),
                decoration: InputDecoration(
                  hintText: 'Describe the issue...',
                  hintStyle: AppTextStyles.body(
                    context,
                    color: AppColors.getTextMuted(
                      context,
                    ).withValues(alpha: 0.65),
                  ),
                  filled: true,
                  fillColor: surfaceColor,
                  contentPadding: EdgeInsets.all(AppSizes.r16),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: borderColor),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: borderColor),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(
                      color: AppColors.primary,
                      width: 1.5,
                    ),
                  ),
                ),
              ),
              SizedBox(height: AppSizes.h16),

              // Compact Send Mail button aligned to the right
              Align(
                alignment: Alignment.centerRight,
                child: PrimaryButton(
                  text: 'Send Mail',
                  isExpanded: false,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: AppSizes.w16,
                    vertical: AppSizes.h8,
                  ),
                  icon: const Icon(
                    Icons.send_rounded,
                    size: 14,
                    color: AppColors.white,
                  ),
                  isLoading: _isSending,
                  onPressed: _sendBugReport,
                ),
              ),
              SizedBox(height: AppSizes.h24),
              const BannerAdWidget(),
            ],
          ),
        ),
      ),
    );
  }
}
