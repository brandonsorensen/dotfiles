import { lstatSync, readFileSync, statSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { type ExtensionAPI, getAgentDir } from "@earendil-works/pi-coding-agent";

export default function agentsLocal(pi: ExtensionAPI) {
  if (process.argv.includes("--no-context-files") || process.argv.includes("-nc")) return;

  pi.on("before_agent_start", ({ systemPromptOptions: options }, ctx) => {
    const globalDir = resolve(getAgentDir());
    const ancestors: string[] = [];
    for (let dir = resolve(options.cwd); ; dir = dirname(dir)) {
      ancestors.unshift(dir);
      if (dirname(dir) === dir) break;
    }

    const blocks: string[] = [];
    for (const dir of new Set([globalDir, ...ancestors])) {
      const path = join(dir, "AGENTS.local.md");
      if (options.contextFiles.some(file => file.path === path)) continue;
      try {
        // Allow Stow-managed global instructions, but don't follow links from a checkout.
        const stat = dir === globalDir ? statSync : lstatSync;
        if (!stat(path, { throwIfNoEntry: false })?.isFile()) continue;
        const text = readFileSync(path, "utf8").trimEnd();
        if (text) blocks.push(`## ${path}\n${text}`);
      } catch {
        ctx.ui.notify(`Could not read ${path}`, "warning");
      }
    }

    if (blocks.length) options.sections.local_instructions = blocks.join("\n\n");
    else delete options.sections.local_instructions;
  });
}
