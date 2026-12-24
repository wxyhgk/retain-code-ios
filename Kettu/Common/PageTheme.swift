/// What every sandboxed page the app draws gets: the theme's tokens under the names the desktop gives
/// them, and no WebRTC.
enum PageTheme {
  /// Disables WebRTC APIs that bypass CSP/navigation checks.
  static let disablePeerConnectionsScript = """
    ['RTCPeerConnection', 'webkitRTCPeerConnection', 'RTCDataChannel', 'RTCIceCandidate',
     'RTCSessionDescription', 'RTCRtpSender', 'RTCRtpReceiver', 'RTCRtpTransceiver'].forEach(function (name) {
      try { Object.defineProperty(window, name, { value: undefined, writable: false, configurable: false }); } catch (e) {}
    });
    """

  static func css(isDark: Bool) -> String {
    if isDark {
      return """
        :root {
          color-scheme: dark;
          --bg-app: #141416;
          --bg-desk: #0e0e10;
          --bg-surface: #212124;
          --bg-subtle: #2a2a2d;
          --bg-raised: #333336;
          --bg-code-block: #1b1b1f;
          --bg-hover: rgba(255, 255, 255, 0.06);
          --text-primary: #e9e9ea;
          --text-secondary: #ababad;
          --text-tertiary: #98989b;
          --border-default: rgba(255, 255, 255, 0.12);
          --border-subtle: rgba(255, 255, 255, 0.08);
          --border-strong: rgba(255, 255, 255, 0.18);
          --focus: #5b9aff;
          --primary-bg: rgba(91, 154, 255, 0.16);
          --primary-foreground: #a3c6ff;
          --attention: #fb8a55;
          --attention-dot: #fa6e28;
          --success: #6fbf8f;
          --success-tint: #1c2b25;
          --warning: #d9b463;
          --warning-tint: #2d281c;
          --danger: #ea8a7d;
          --danger-tint: #2d2022;
          --danger-border: #413539;
          --merged: #b798d4;
          --agent-teal: #45a99a;
          --primary-from: rgba(91, 154, 255, 0.16);
          --primary-hover-from: rgba(91, 154, 255, 0.23);
          --font-sans: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
          --font-mono: ui-monospace, SFMono-Regular, Menlo, monospace;
        }
        """
    }
    return """
      :root {
        color-scheme: light;
        --bg-app: #ffffff;
        --bg-desk: #f6f6f7;
        --bg-surface: #ffffff;
        --bg-subtle: #f4f4f5;
        --bg-raised: #ffffff;
        --bg-code-block: #f5f5f7;
        --bg-hover: rgba(0, 0, 0, 0.04);
        --text-primary: #1f1f1f;
        --text-secondary: #5c5c5c;
        --text-tertiary: #6e6e6e;
        --border-default: rgba(0, 0, 0, 0.10);
        --border-subtle: rgba(0, 0, 0, 0.06);
        --border-strong: rgba(0, 0, 0, 0.16);
        --focus: #0060e2;
        --primary-bg: rgba(0, 96, 226, 0.09);
        --primary-foreground: #0a59cc;
        --attention: #c2410c;
        --attention-dot: #fa5615;
        --success: #2e7550;
        --success-tint: #eaf1ed;
        --warning: #936600;
        --warning-tint: #f9f4e6;
        --danger: #ac3b2d;
        --danger-tint: #faf3f2;
        --danger-border: #f0dcd9;
        --merged: #6f4c8e;
        --agent-teal: #2f8f83;
        --primary-from: rgba(0, 96, 226, 0.09);
        --primary-hover-from: rgba(0, 96, 226, 0.14);
        --font-sans: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
        --font-mono: ui-monospace, SFMono-Regular, Menlo, monospace;
      }
      """
  }
}
