import 'package:livekit_client/livekit_client.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_avatar.dart';
import '../../../core/widgets/verified_badge.dart';
import '../data/calls_controller.dart';
import '../models/call_session.dart';

/// Full-screen call surface for incoming, outgoing and active 1:1 calls.
///
/// The controller owns media; this screen is disposable. Popping it never ends
/// a connected call (use the explicit end button), which keeps navigation safe.
class CallScreen extends StatefulWidget {
  final CallsController controller;

  const CallScreen({super.key, required this.controller});

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  CallsController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _close() async {
    await _controller.dismiss();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final call = _controller.call;
    if (call == null) {
      return const Scaffold(
        backgroundColor: Color(0xFF06100E),
        body: Center(
          child: Text(
            'Qo‘ng‘iroq yakunlandi',
            style: TextStyle(color: Colors.white70, fontSize: 14),
          ),
        ),
      );
    }

    final phase = _controller.phase;
    final isVideoSurface =
        call.isVideo &&
        (phase == CallPhase.active || phase == CallPhase.reconnecting) &&
        _controller.remoteVideoTrack != null;

    return PopScope(
      canPop:
          phase == CallPhase.active ||
          phase == CallPhase.reconnecting ||
          phase == CallPhase.ended ||
          phase == CallPhase.failed,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBack(phase);
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF06100E),
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (isVideoSurface)
              _buildRemoteVideo()
            else
              _buildAudioBackdrop(call, phase),
            if (isVideoSurface) _buildVideoScrim(),
            SafeArea(
              child: Column(
                children: [
                  _buildTopBar(call, phase),
                  Expanded(
                    child: isVideoSurface
                        ? const SizedBox.expand()
                        : _buildIdentity(call, phase),
                  ),
                  _buildBottom(call, phase),
                ],
              ),
            ),
            if (isVideoSurface && _controller.localVideoTrack != null)
              _buildLocalPreview(),
          ],
        ),
      ),
    );
  }

  void _handleBack(CallPhase phase) {
    if (phase == CallPhase.incoming) {
      _controller.rejectCall();
      Navigator.of(context).pop();
      return;
    }
    if (phase == CallPhase.outgoing) {
      _controller.cancelCall();
      Navigator.of(context).pop();
      return;
    }
    Navigator.of(context).pop();
  }

  Widget _buildRemoteVideo() {
    final track = _controller.remoteVideoTrack;
    if (track == null) return const ColoredBox(color: Color(0xFF06100E));
    return VideoTrackRenderer(track, fit: VideoViewFit.cover);
  }

  Widget _buildLocalPreview() {
    final track = _controller.localVideoTrack;
    if (track == null) return const SizedBox.shrink();
    return Positioned(
      top: MediaQuery.paddingOf(context).top + 64,
      right: 16,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          width: 108,
          height: 152,
          child: VideoTrackRenderer(
            track,
            fit: VideoViewFit.cover,
            mirrorMode: VideoViewMirrorMode.mirror,
          ),
        ),
      ),
    );
  }

  Widget _buildVideoScrim() {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.black.withAlpha(120),
              Colors.transparent,
              Colors.transparent,
              Colors.black.withAlpha(160),
            ],
            stops: const [0, 0.22, 0.62, 1],
          ),
        ),
      ),
    );
  }

  Widget _buildAudioBackdrop(CallSession call, CallPhase phase) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF071512), Color(0xFF0D2621), Color(0xFF06100E)],
        ),
      ),
      child: Center(
        child: Container(
          width: 320,
          height: 320,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                AppColors.primary.withAlpha(
                  phase == CallPhase.active ? 38 : 24,
                ),
                Colors.transparent,
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(CallSession call, CallPhase phase) {
    final canMinimize =
        phase == CallPhase.active ||
        phase == CallPhase.reconnecting ||
        phase == CallPhase.connecting;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 12, 0),
      child: Row(
        children: [
          IconButton(
            tooltip: canMinimize ? 'Kichiklashtirish' : 'Orqaga',
            onPressed: () => _handleBack(phase),
            icon: Icon(
              canMinimize
                  ? Icons.keyboard_arrow_down_rounded
                  : Icons.close_rounded,
              color: Colors.white,
            ),
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.white.withAlpha(22),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: Colors.white.withAlpha(30)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  call.isVideo ? Icons.videocam_rounded : Icons.call_rounded,
                  size: 13,
                  color: Colors.white70,
                ),
                const SizedBox(width: 5),
                Text(
                  call.isVideo ? 'Video' : 'Audio',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIdentity(CallSession call, CallPhase phase) {
    final ringing = phase == CallPhase.incoming || phase == CallPhase.outgoing;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _PulseRing(
          active: ringing,
          child: AppAvatar(
            name: call.peer.name,
            imageUrl: call.peer.avatarUrl,
            size: 124,
          ),
        ),
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  call.peer.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 25,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              if (call.peer.verified) ...[
                const SizedBox(width: 6),
                const VerifiedBadge(size: 17),
              ],
            ],
          ),
        ),
        if (call.peer.formattedHandle.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(
            call.peer.formattedHandle,
            style: TextStyle(
              color: Colors.white.withAlpha(150),
              fontSize: 12.5,
            ),
          ),
        ],
        const SizedBox(height: 18),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: Text(
            _controller.statusLabel,
            key: ValueKey(_controller.statusLabel),
            style: TextStyle(
              color: phase == CallPhase.failed
                  ? const Color(0xFFFCA5A5)
                  : Colors.white.withAlpha(205),
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBottom(CallSession call, CallPhase phase) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.black.withAlpha(120)],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (phase == CallPhase.ended || phase == CallPhase.failed)
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                onPressed: _close,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: const Text(
                  'Yopish',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
            )
          else if (phase == CallPhase.incoming)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _CallAction(
                  icon: Icons.call_end_rounded,
                  label: 'Rad etish',
                  background: AppColors.danger,
                  foreground: Colors.white,
                  onTap: _controller.rejectCall,
                ),
                _CallAction(
                  icon: call.isVideo
                      ? Icons.videocam_rounded
                      : Icons.call_rounded,
                  label: 'Qabul qilish',
                  background: AppColors.success,
                  foreground: Colors.white,
                  onTap: _controller.acceptCall,
                ),
              ],
            )
          else if (phase == CallPhase.outgoing ||
              phase == CallPhase.connecting) ...[
            _CallAction(
              icon: Icons.call_end_rounded,
              label: phase == CallPhase.outgoing ? 'Bekor qilish' : 'Tugatish',
              background: AppColors.danger,
              foreground: Colors.white,
              onTap: phase == CallPhase.outgoing
                  ? _controller.cancelCall
                  : _controller.endCall,
            ),
          ] else ...[
            if (call.isVideo) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _CallAction(
                    icon: _controller.isMuted
                        ? Icons.mic_off_rounded
                        : Icons.mic_rounded,
                    label: _controller.isMuted ? 'Ovoz o‘chiq' : 'Mikrofon',
                    background: _controller.isMuted
                        ? Colors.white
                        : Colors.white.withAlpha(24),
                    foreground: _controller.isMuted
                        ? const Color(0xFF111827)
                        : Colors.white,
                    onTap: _controller.toggleMute,
                  ),
                  _CallAction(
                    icon: _controller.isCameraEnabled
                        ? Icons.videocam_rounded
                        : Icons.videocam_off_rounded,
                    label: 'Kamera',
                    background: !_controller.isCameraEnabled
                        ? Colors.white
                        : Colors.white.withAlpha(24),
                    foreground: !_controller.isCameraEnabled
                        ? const Color(0xFF111827)
                        : Colors.white,
                    onTap: _controller.toggleCamera,
                  ),
                  _CallAction(
                    icon: Icons.cameraswitch_rounded,
                    label: 'Almashtirish',
                    background: Colors.white.withAlpha(24),
                    foreground: Colors.white,
                    onTap: _controller.switchCamera,
                  ),
                  _CallAction(
                    icon: _controller.isSpeakerOn
                        ? Icons.volume_up_rounded
                        : Icons.volume_down_rounded,
                    label: 'Ovoz',
                    background: Colors.white.withAlpha(24),
                    foreground: Colors.white,
                    onTap: _controller.toggleSpeaker,
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _CallAction(
                icon: Icons.call_end_rounded,
                label: 'Tugatish',
                background: AppColors.danger,
                foreground: Colors.white,
                onTap: _controller.endCall,
              ),
            ] else
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _CallAction(
                    icon: _controller.isSpeakerOn
                        ? Icons.volume_up_rounded
                        : Icons.volume_down_rounded,
                    label: 'Karnay',
                    background: _controller.isSpeakerOn
                        ? Colors.white
                        : Colors.white.withAlpha(24),
                    foreground: _controller.isSpeakerOn
                        ? const Color(0xFF111827)
                        : Colors.white,
                    onTap: _controller.toggleSpeaker,
                  ),
                  _CallAction(
                    icon: _controller.isMuted
                        ? Icons.mic_off_rounded
                        : Icons.mic_rounded,
                    label: _controller.isMuted ? 'Ovoz o‘chiq' : 'Mikrofon',
                    background: _controller.isMuted
                        ? Colors.white
                        : Colors.white.withAlpha(24),
                    foreground: _controller.isMuted
                        ? const Color(0xFF111827)
                        : Colors.white,
                    onTap: _controller.toggleMute,
                  ),
                  _CallAction(
                    icon: Icons.call_end_rounded,
                    label: 'Tugatish',
                    background: AppColors.danger,
                    foreground: Colors.white,
                    onTap: _controller.endCall,
                  ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}

class _CallAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback onTap;

  const _CallAction({
    required this.icon,
    required this.label,
    required this.background,
    required this.foreground,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: background,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: SizedBox(
                width: 62,
                height: 62,
                child: Icon(icon, color: foreground, size: 26),
              ),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _PulseRing extends StatefulWidget {
  final bool active;
  final Widget child;

  const _PulseRing({required this.active, required this.child});

  @override
  State<_PulseRing> createState() => _PulseRingState();
}

class _PulseRingState extends State<_PulseRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _animation.repeat();
  }

  @override
  void didUpdateWidget(covariant _PulseRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      _animation.repeat();
    } else if (!widget.active && oldWidget.active) {
      _animation.stop();
      _animation.value = 0;
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, child) {
        final value = widget.active ? _animation.value : 0.0;
        return Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 124 + 46 * value,
              height: 124 + 46 * value,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppColors.primary.withAlpha(
                    (90 * (1 - value)).round().clamp(0, 90),
                  ),
                  width: 1.4,
                ),
              ),
            ),
            child!,
          ],
        );
      },
      child: widget.child,
    );
  }
}
