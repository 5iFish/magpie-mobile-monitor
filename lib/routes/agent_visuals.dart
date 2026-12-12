import 'package:material_ui/material_ui.dart';

// Adapted from Magpie's routing/client.js (PALETTE, HUES, hueOf) and
// internal/agent/*.go icon registry. Twelve quiet hues around the wheel,
// intentionally omitting red so an agent is never mistaken for a failure.
const List<Color> routeAgentPalette = [
  Color(0xFFD97757),
  Color(0xFFBD8638),
  Color(0xFFA59234),
  Color(0xFF849E4A),
  Color(0xFF5AA66C),
  Color(0xFF25A98F),
  Color(0xFF00A6B0),
  Color(0xFF2E9FC9),
  Color(0xFF5E95D7),
  Color(0xFF858AD7),
  Color(0xFFA47FCA),
  Color(0xFFBB77B1),
];

const Map<String, int> _presetHues = {
  'claude': 0,
  'claude-desktop': 0,
  'codex': 9,
  'gemini': 7,
  'copilot': 10,
  'copilot-app': 10,
  'cursor': 5,
  'opencode': 2,
  'crush': 11,
  'goose': 3,
  'pi': 4,
  'omp': 11,
  'omo': 10,
  'dsh': 6,
  'commandcode': 1,
  'mimocode': 8,
  'deveco': 7,
  'zcode': 1,
  'antigravity': 7,
  'agy': 7,
};

@immutable
class IconAssetSpec {
  const IconAssetSpec(this.assetPath, {this.monochrome = false});

  final String assetPath;
  final bool monochrome;
}

const _colorAgents = <String, String>{
  'claude': 'claudecode-color',
  'claude-code': 'claudecode-color',
  'claudecode': 'claudecode-color',
  'cc': 'claudecode-color',
  'claude-desktop': 'claude-color',
  'claude-app': 'claude-color',
  'codex': 'codex-color',
  'gemini': 'geminicli-color',
  'gemini-cli': 'geminicli-color',
  'geminicli': 'geminicli-color',
  'agy': 'antigravity-color',
  'antigravity': 'antigravity-color',
  'antigravity-cli': 'antigravity-color',
  'antigravity-app': 'antigravity-color',
  'agy-app': 'antigravity-color',
  'qwen': 'qwen-color',
  'qwen-code': 'qwen-color',
  'qwen-cli': 'qwen-color',
  'cherrystudio': 'cherrystudio-color',
  'cherry-studio': 'cherrystudio-color',
  'amp': 'amp-color',
  'codebuddy': 'codebuddy-color',
  'codebuddy-code': 'codebuddy-color',
  'cbc': 'codebuddy-color',
  'craft-agents': 'craft-agents-color',
  'craft': 'craft-agents-color',
  'craftagents': 'craft-agents-color',
  'craft-agent': 'craft-agents-color',
  'lobehub': 'lobehub-color',
  'minimax-code': 'minimax-color',
  'mcode': 'minimax-color',
  'dim': 'dim-color',
  'dimcode': 'dim-color',
  'dima': 'dim-color',
  'nanobot': 'nanobot-color',
  'nanobot-ai': 'nanobot-color',
  'zcode': 'zcode',
  'z-code': 'zcode',
  'crush': 'crush',
  'orca': 'orca',
  'copilot-app': 'copilot-app',
  'github-copilot': 'copilot-app',
  'alma': 'alma',
  'snow': 'snow',
  'snow-cli': 'snow',
  'snow-ai': 'snow',
  'openbot': 'openbot',
  'open-bot': 'openbot',
};

const _monoAgents = <String, String>{
  'cursor': 'cursor',
  'cursor-cli': 'cursor',
  'cursor-agent': 'cursor',
  'copilot': 'githubcopilot',
  'copilot-cli': 'githubcopilot',
  'gh-copilot': 'githubcopilot',
  'githubcopilot': 'githubcopilot',
  'opencode': 'opencode',
  'cline': 'cline',
  'cline-cli': 'cline',
  'roocode': 'roocode',
  'roo': 'roocode',
  'roo-code': 'roocode',
  'windsurf': 'windsurf',
  'zed': 'zed',
  'trae': 'trae',
  'kimi': 'kimi',
  'kimi-code': 'kimi',
  'kimi-cli': 'kimi',
  'goose': 'goose',
  'pi': 'pi',
  'devin': 'devin',
  'droid': 'factory',
  'factory': 'factory',
  'factory-droid': 'factory',
  'hermes': 'hermes',
  'hermes-agent': 'hermes',
  'openclaw': 'openclaw',
  'raycast': 'raycast',
  'raycast-ai': 'raycast',
  'vscode': 'vscode',
  'curl': 'curl',
  'grok': 'xai',
  'grok-build': 'xai',
  'xai': 'xai',
  'grok-app': 'grok',
  'grokapp': 'grok',
  'omp': 'omp',
  'oh-my-pi': 'omp',
  'jcode': 'jcode',
  'obsidian': 'obsidian',
  'obsidian-copilot': 'obsidian',
  'qoder': 'qoder',
  't3code': 't3code',
  't3': 't3code',
  't3-code': 't3code',
  'stepcode': 'stepfun',
  'stepfun': 'stepfun',
};

const _colorProviders = <String, String>{
  'gemini': 'gemini-color',
  'google': 'gemini-color',
  'agy': 'antigravity-color',
  'antigravity': 'antigravity-color',
  'codex': 'codex-color',
  'claude': 'claude-color',
  'deepseek': 'deepseek-color',
  'vertex': 'vertexai-color',
  'vertexai': 'vertexai-color',
  'bedrock': 'bedrock-color',
  'aws': 'bedrock-color',
  'azure': 'azure-color',
  'azureai': 'azure-color',
  'mistral': 'mistral-color',
  'together': 'together-color',
  'volcengine': 'volcengine-color',
  'doubao': 'volcengine-color',
  'ark': 'volcengine-color',
  'zhipu': 'zhipu-color',
  'glm': 'zhipu-color',
  'siliconcloud': 'siliconcloud-color',
  'siliconflow': 'siliconcloud-color',
  'perplexity': 'perplexity-color',
  'cohere': 'cohere-color',
  'cloudflare': 'cloudflare-color',
  'fireworks': 'fireworks-color',
  'qwen': 'qwen-color',
  'dashscope': 'qwen-color',
  'bailian': 'qwen-color',
  'minimax': 'minimax-color',
};

const _monoProviders = <String, String>{
  'anthropic': 'anthropic',
  'openai': 'openai',
  'openrouter': 'openrouter',
  'ollama': 'ollama',
  'groq': 'groq',
  'moonshot': 'moonshot',
  'kimi': 'kimi',
  'xai': 'xai',
  'grok': 'xai',
  'copilot': 'githubcopilot',
  'github': 'githubcopilot',
  'stepfun': 'stepfun',
};

String normalizeAgentId(String raw) {
  final trimmed = raw.trim().toLowerCase();
  if (trimmed.isEmpty) return '';
  final withoutProfile = trimmed.split('#').first.split('·').first.trim();
  final slug = withoutProfile
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return switch (slug) {
    'claude-code' || 'claudecode' || 'cc' => 'claude',
    'claude-app' => 'claude-desktop',
    'gemini-cli' || 'geminicli' => 'gemini',
    'cursor-cli' || 'cursor-agent' => 'cursor',
    'copilot-cli' || 'gh-copilot' || 'githubcopilot' => 'copilot',
    'github-copilot' => 'copilot-app',
    'antigravity-cli' || 'antigravity-app' || 'agy-app' => 'antigravity',
    'z-code' => 'zcode',
    'oh-my-pi' => 'omp',
    'factory-droid' || 'factory' => 'droid',
    'qwen-code' || 'qwen-cli' => 'qwen',
    'kimi-code' || 'kimi-cli' => 'kimi',
    'cherry-studio' => 'cherrystudio',
    'roo-code' || 'roo' => 'roocode',
    'hermes-agent' => 'hermes',
    'mcode' => 'minimax-code',
    't3' || 't3-code' => 't3code',
    _ => slug,
  };
}

Color agentRouteColor(String agent, {Color? fallback}) {
  final id = normalizeAgentId(agent);
  if (id.isEmpty) return fallback ?? routeAgentPalette.first;
  final preset =
      _presetHues[id] ?? _presetHues[id.split('-').first];
  if (preset != null) {
    return routeAgentPalette[preset % routeAgentPalette.length];
  }
  var hash = 0;
  for (final code in id.codeUnits) {
    hash = ((hash * 31) + code) & 0xFFFFFFFF;
  }
  return routeAgentPalette[hash % routeAgentPalette.length];
}

IconAssetSpec? agentIconSpec(String agent) {
  final trimmed = agent.trim().toLowerCase();
  if (trimmed.isEmpty) return null;
  if (trimmed == 'magpie' || trimmed.startsWith('magpie-')) {
    return const IconAssetSpec('assets/magpie-bird.png', monochrome: true);
  }
  final normalized = normalizeAgentId(trimmed);
  final candidates = <String>[
    normalized,
    trimmed.replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), ''),
    normalized.split('-').first,
  ];
  for (final key in candidates) {
    if (key.isEmpty) continue;
    final colorIcon = _colorAgents[key];
    if (colorIcon != null) {
      return IconAssetSpec('assets/icons/$colorIcon.png');
    }
    final monoIcon = _monoAgents[key];
    if (monoIcon != null) {
      return IconAssetSpec('assets/icons/$monoIcon.png', monochrome: true);
    }
  }
  return null;
}

IconAssetSpec? providerIconSpec(String? provider) {
  if (provider == null) return null;
  final raw = provider.trim().toLowerCase();
  if (raw.isEmpty) return null;
  final stripped = raw.replaceFirst(RegExp(r'^plugin:'), '');
  final tokens = stripped
      .split(RegExp(r'[^a-z0-9]+'))
      .where((part) => part.isNotEmpty)
      .toList();
  for (final candidate in [stripped, ...tokens]) {
    final colorIcon = _colorProviders[candidate];
    if (colorIcon != null) {
      return IconAssetSpec('assets/icons/$colorIcon.png');
    }
    final monoIcon = _monoProviders[candidate];
    if (monoIcon != null) {
      return IconAssetSpec('assets/icons/$monoIcon.png', monochrome: true);
    }
  }
  return null;
}

class AgentBadgeIcon extends StatelessWidget {
  const AgentBadgeIcon({
    super.key,
    required this.agent,
    this.size = 22,
    this.color,
  });

  final String agent;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    final accent = color ?? agentRouteColor(agent, fallback: theme.colorScheme.primary);
    final spec = agentIconSpec(agent);
    if (spec != null) {
      return Image.asset(
        spec.assetPath,
        width: size,
        height: size,
        color: spec.monochrome ? ink : null,
        colorBlendMode: spec.monochrome ? BlendMode.srcIn : null,
        filterQuality: FilterQuality.medium,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => _FallbackBadge(
          label: agent,
          size: size,
          accent: accent,
        ),
      );
    }
    return _FallbackBadge(
      label: agent,
      size: size,
      accent: accent,
    );
  }
}

class ProviderBadgeIcon extends StatelessWidget {
  const ProviderBadgeIcon({
    super.key,
    required this.provider,
    this.size = 14,
  });

  final String? provider;
  final double size;

  @override
  Widget build(BuildContext context) {
    final spec = providerIconSpec(provider);
    if (spec == null) return const SizedBox.shrink();
    final ink = Theme.of(context).colorScheme.onSurface;
    return Image.asset(
      spec.assetPath,
      width: size,
      height: size,
      color: spec.monochrome ? ink : null,
      colorBlendMode: spec.monochrome ? BlendMode.srcIn : null,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
  }
}

class _FallbackBadge extends StatelessWidget {
  const _FallbackBadge({
    required this.label,
    required this.size,
    required this.accent,
  });

  final String label;
  final double size;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final initials = _initials(label);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(size * 0.28),
        border: Border.all(color: accent.withValues(alpha: 0.4)),
      ),
      child: initials == null
          ? Icon(Icons.terminal_rounded, size: size * 0.65, color: accent)
          : Text(
              initials,
              maxLines: 1,
              style: TextStyle(
                fontSize: size * 0.45,
                fontWeight: FontWeight.w700,
                height: 1,
                color: accent,
              ),
            ),
    );
  }

  String? _initials(String value) {
    final parts = value
        .trim()
        .split(RegExp(r'[\s_-]+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return null;
    if (parts.length == 1) {
      final word = parts.single;
      return word.substring(0, word.length >= 2 ? 2 : 1).toUpperCase();
    }
    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }
}
