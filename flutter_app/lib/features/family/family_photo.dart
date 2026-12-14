import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/i18n/ui_text.dart';
import '../../models/family_member.dart';
import '../../store/app_store.dart';

Future<Uint8List> _loadPhoto(XFile file) async {
  if (await file.length() > 12 * 1024 * 1024) {
    throw const FormatException('Photo too large');
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(
    await file.readAsBytes(),
  );
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      if (descriptor.width > 1600 || descriptor.height > 1600) {
        throw const FormatException('Photo dimensions too large');
      }
      final landscape = descriptor.width >= descriptor.height;
      final longestSide = landscape ? descriptor.width : descriptor.height;
      for (final size in [640, 480, 320, 240]) {
        final length = size.clamp(1, longestSide);
        final codec = await descriptor.instantiateCodec(
          targetWidth: landscape ? length : null,
          targetHeight: landscape ? null : length,
        );
        try {
          final frame = await codec.getNextFrame();
          try {
            // Store pixels only, so the profile does not share original photo metadata.
            final image = await frame.image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            if (image != null &&
                image.lengthInBytes <= FamilyMember.maxPhotoBytes) {
              return image.buffer.asUint8List(
                image.offsetInBytes,
                image.lengthInBytes,
              );
            }
          } finally {
            frame.image.dispose();
          }
        } finally {
          codec.dispose();
        }
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
  throw const FormatException('Photo too large');
}

class FamilyPhoto extends StatelessWidget {
  const FamilyPhoto({
    super.key,
    required this.member,
    required this.fallback,
    required this.size,
    this.borderRadius = 100,
    this.zoom = true,
  });

  final FamilyMember? member;
  final Widget fallback;
  final double size;
  final double borderRadius;
  final bool zoom;

  @override
  Widget build(BuildContext context) {
    final member = this.member;
    final photo = member?.photo;
    if (member == null || photo == null) return fallback;
    final thumbnail = ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Image.memory(
        photo,
        width: size,
        height: size,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
    if (!zoom) return thumbnail;
    return IconButton(
      key: ValueKey('view-profile-photo-${member.id}'),
      tooltip: uiCopy(context, 'View profile photo'),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
      onPressed: () => showFamilyPhoto(context, member),
      icon: thumbnail,
    );
  }
}

Future<void> showFamilyPhoto(BuildContext context, FamilyMember member) async {
  final photo = member.photo;
  if (photo == null) return;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(member.name),
              trailing: IconButton(
                tooltip: uiCopy(dialogContext, 'Close'),
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(dialogContext),
              ),
            ),
            Flexible(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: InteractiveViewer(
                  maxScale: 4,
                  child: Image.memory(
                    photo,
                    width: double.infinity,
                    fit: BoxFit.contain,
                    semanticLabel: member.name,
                    errorBuilder: (_, _, _) =>
                        const Center(child: UiText('Unable to open photo')),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class ProfilePhotoAction extends StatefulWidget {
  const ProfilePhotoAction({super.key, this.member, this.pickOnOpen = false});

  /// A null member means the profile for this phone.
  final FamilyMember? member;
  final bool pickOnOpen;

  @override
  State<ProfilePhotoAction> createState() => _ProfilePhotoActionState();
}

class _ProfilePhotoActionState extends State<ProfilePhotoAction> {
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    if (widget.pickOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) _pick();
      });
    }
  }

  Future<void> _pick() async {
    if (_picking) return;
    setState(() => _picking = true);
    final store = context.read<AppStore>();
    final memberId = widget.member?.id ?? store.thisPhoneProfile?.id;
    final familyCode = store.sync.familyCode;
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 640,
        maxHeight: 640,
        imageQuality: 75,
        requestFullMetadata: false,
      );
      if (file == null || !mounted || store.sync.familyCode != familyCode) {
        return;
      }
      final bytes = await _loadPhoto(file);
      if (!mounted || store.sync.familyCode != familyCode) return;
      if (memberId == null) store.ensureThisPhoneInFamily();
      final id = memberId ?? store.thisPhoneProfile?.id;
      if (id != null) store.setFamilyProfilePhoto(id, bytes);
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: UiText('Choose a smaller JPG or PNG photo')),
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final member = widget.member ?? store.thisPhoneProfile;
    final hasPhoto = member?.photo != null;
    return Wrap(
      alignment: WrapAlignment.center,
      children: [
        TextButton.icon(
          onPressed: _picking ? null : _pick,
          icon: Icon(
            hasPhoto ? Icons.edit_outlined : Icons.add_a_photo_outlined,
          ),
          label: UiText(hasPhoto ? 'Change photo' : 'Add photo'),
        ),
        if (hasPhoto)
          IconButton(
            tooltip: uiCopy(context, 'Remove photo'),
            icon: const Icon(Icons.delete_outline),
            onPressed: _picking
                ? null
                : () => store.setFamilyProfilePhoto(member!.id, null),
          ),
      ],
    );
  }
}
