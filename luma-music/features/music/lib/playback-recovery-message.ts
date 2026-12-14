export type PlaybackRecoveryCode =
  | "source_unavailable"
  | "source_rate_limited"
  | "source_temporarily_unavailable"
  | "source_authentication_required"
  | "service_busy"
  | string
  | undefined;

export function playbackRecoveryMessage(code: PlaybackRecoveryCode): string {
  switch (code) {
    case "source_unavailable":
      return "This track isn’t available from the current audio source.";
    case "source_rate_limited":
      return "The audio provider is limiting requests. Wait a moment, then retry.";
    case "source_temporarily_unavailable":
      return "The audio provider is temporarily unavailable. Try again shortly.";
    case "source_authentication_required":
      return "The audio provider requested verification, so Luma couldn’t load this track. Try again in a little while.";
    case "service_busy":
      return "Luma is handling many requests right now. Wait a moment, then retry.";
    default:
      return "Luma’s audio service is temporarily unavailable.";
  }
}
