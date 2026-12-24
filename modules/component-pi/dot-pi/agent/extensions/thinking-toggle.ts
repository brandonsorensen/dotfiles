import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

// Hide or show thinking without saving it. Pi's built-in toggle (ctrl+t) writes
// hideThinkingBlock to settings.json. This one needs that setting to be false.
export default function thinkingToggle(pi: ExtensionAPI) {
  let hidden = false;

  pi.registerMarkdownTransformer(
    markdown => (hidden ? "Thinking..." : markdown),
    { messageTypes: ["assistant-thinking"] },
  );

  pi.registerShortcut("alt+t", {
    description: "Toggle thinking blocks for this session",
    handler: ctx => {
      hidden = !hidden;
      // Resetting the label re-renders every assistant message.
      ctx.ui.setHiddenThinkingLabel();
      ctx.ui.notify(`Thinking blocks: ${hidden ? "hidden" : "visible"} (this session)`, "info");
    },
  });
}
