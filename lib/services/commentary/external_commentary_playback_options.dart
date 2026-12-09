import 'package:video_player/video_player.dart';

/// The video is muted while Anis FM plays through just_audio in a second
/// player. Allow both players to coexist without ExoPlayer requesting
/// exclusive audio focus and automatically pausing the live video stream.
final VideoPlayerOptions externalCommentaryVideoPlayerOptions =
    VideoPlayerOptions(mixWithOthers: true);
