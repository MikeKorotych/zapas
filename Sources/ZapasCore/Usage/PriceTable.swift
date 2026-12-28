// Made by Tools/make-prices.sh from https://models.dev (MIT). Do not edit by hand.
extension Prices {
    static let bundledOn = "2026-12-28"
    /// Dollars for a million tokens: input, output, cache read, cache write, then the same for prompts longer than so many tokens.
    static let table = """
    claude-fable-5 10 50 1 12.5
    claude-fable-5-1 10 50 0.25 12.5
    claude-fable-5-2 8 40 0.2 10
    claude-haiku-4-5 1 5 0.1 1.25
    claude-haiku-4-5-20251001 1 5 0.1 1.25
    claude-haiku-5-5 0.1 0.5 0.01 0.125 > 100000 0.5 2.5 0.05 0.625
    claude-opus-4-5 5 25 0.5 6.25
    claude-opus-4-5-20251101 5 25 0.5 6.25
    claude-opus-4-6 5 25 0.5 6.25
    claude-opus-4-7 5 25 0.5 6.25
    claude-opus-4-8 5 25 0.5 6.25
    claude-opus-5 5 25 0.5 6.25
    claude-opus-5-5 4 20 0.2 5
    claude-opus-5-6 4 20 0.2 5
    claude-sonnet-4-6 3 15 0.3 3.75
    claude-sonnet-5 2 10 0.2 2.5
    claude-sonnet-5-5 2 10 0.1 2.5
    claude-sonnet-5-6 2 10 0.1 2.5
    gpt-4.1 2 8 0.5 -
    gpt-4.1-mini 0.4 1.6 0.1 -
    gpt-4o 2.5 10 1.25 -
    gpt-4o-2024-08-06 2.5 10 1.25 -
    gpt-4o-2024-11-20 2.5 10 1.25 -
    gpt-4o-mini 0.15 0.6 0.075 -
    gpt-5.1 1.25 10 0.125 -
    gpt-5.2 1.75 14 0.175 -
    gpt-5.2-pro 21 168 - -
    gpt-5.3-codex 1.75 14 0.175 -
    gpt-5.4 2.5 15 0.25 - > 272000 5 22.5 0.5 -
    gpt-5.4-mini 0.75 4.5 0.075 -
    gpt-5.4-nano 0.2 1.25 0.02 -
    gpt-5.4-pro 30 180 - - > 272000 60 270 - -
    gpt-5.5 5 30 0.5 - > 272000 10 45 1 -
    gpt-5.5-pro 30 180 - - > 272000 60 270 - -
    gpt-5.6 5 30 0.5 6.25 > 272000 10 45 1 12.5
    gpt-5.6-luna 0.2 1.2 0.02 0.25 > 272000 0.4 1.8 0.04 0.5
    gpt-5.6-sol 5 30 0.5 6.25 > 272000 10 45 1 12.5
    gpt-5.6-terra 2 12 0.2 2.5 > 272000 4 18 0.4 5
    gpt-6-astra 10 50 1 12.5 > 272000 20 75 2 25
    gpt-6-astra-healthcare 10 50 1 - > 272000 20 75 2 -
    gpt-6-luna 0.1 0.5 0.01 0.125 > 272000 0.2 0.75 0.02 0.25
    gpt-6-luna-healthcare 0.1 0.5 0.01 0.125 > 272000 0.2 0.75 0.02 0.25
    gpt-6-sol 2 10 0.2 2.5 > 272000 4 15 0.4 5
    gpt-6.1-sol 2 10 0.1 2.5 > 272000 4 15 0.2 5
    gpt-6.1-sol-healthcare 2 10 0.1 - > 272000 4 15 0.2 -
    gpt-6.1-terra 1 5 0.05 1.25 > 272000 2 7.5 0.1 2.5
    gpt-6.1-terra-healthcare 1 5 0.05 1.25 > 272000 2 7.5 0.1 2.5
    gpt-6.2-astra 8 40 0.4 10 > 272000 16 60 0.8 20
    gpt-6.2-astra-healthcare 8 40 0.4 10 > 272000 16 60 0.8 20
    gpt-6.2-sol 2 10 0.1 2.5 > 272000 4 15 0.2 5
    gpt-6.2-sol-healthcare 2 10 0.1 2.5 > 272000 4 15 0.2 5
    gpt-6.3-astra 8 40 0.4 10 > 272000 16 60 0.8 20
    gpt-6.3-astra-healthcare 8 40 0.4 10 > 272000 16 60 0.8 20
    gpt-daybreak-blue-latest 5 30 0.5 6.25 > 272000 10 45 1 12.5
    gpt-daybreak-red-latest 12.5 75 1.25 15.625
    text-embedding-3-large 0.13 0 - -
    text-embedding-3-small 0.02 0 - -
    text-embedding-ada-002 0.1 0 - -
    deep-research-max-preview-04-2026 2 12 0.2 - > 200000 4 18 0.4 -
    deep-research-preview-04-2026 2 12 0.2 - > 200000 4 18 0.4 -
    gemini-2.5-flash 0.3 2.5 0.03 -
    gemini-2.5-flash-image 0.3 2.5 - -
    gemini-2.5-flash-lite 0.1 0.4 0.01 -
    gemini-2.5-flash-preview-tts 0.5 10 - -
    gemini-2.5-pro 1.5 7.5 0.15 -
    gemini-2.5-pro-preview-tts 1 20 - -
    gemini-3-flash-preview 0.5 3 0.05 -
    gemini-3-pro-image 2 12 - -
    gemini-3.1-flash-image 0.5 3 - -
    gemini-3.1-flash-lite 0.25 1.5 0.025 -
    gemini-3.1-flash-lite-image 0.25 1.5 - -
    gemini-3.1-flash-live-preview 0.75 4.5 - -
    gemini-3.1-flash-tts-preview 1 20 - -
    gemini-3.1-pro-preview 2 12 0.2 - > 200000 4 18 0.4 -
    gemini-3.1-pro-preview-customtools 2 12 0.2 - > 200000 4 18 0.4 -
    gemini-3.5-flash 1.5 7.5 0.15 -
    gemini-3.5-flash-lite 0.3 2.5 0.03 -
    gemini-3.5-live-translate-preview 3.5 21 - -
    gemini-3.6-flash 1.5 7.5 0.15 -
    gemini-3.7-flash 1.5 7.5 0.15 -
    gemini-3.8-flash 1.5 7.5 0.15 -
    gemini-4-argon 4 20 0.2 -
    gemini-4-carbon 4 20 0.2 -
    gemini-4-hydrogen 1.5 7.5 0.075 -
    gemini-4-neon 3 15 0.15 -
    gemini-embedding-001 0.15 0 - -
    gemini-embedding-2 0.2 0 - -
    gemini-flash-latest 1.5 7.5 0.15 -
    gemini-flash-lite-latest 0.3 2.5 0.03 -
    gemini-helium 1.5 7.5 0.075 -
    gemini-pro-latest 2 12 0.2 - > 200000 4 18 0.4 -
    grok-4.20-0309-non-reasoning 1.25 2.5 0.2 - > 200000 2.5 5 0.4 -
    grok-4.20-0309-reasoning 1.25 2.5 0.2 - > 200000 2.5 5 0.4 -
    grok-4.20-multi-agent-0309 1.25 2.5 0.2 - > 200000 2.5 5 0.4 -
    grok-4.3 1.25 2.5 0.2 - > 200000 2.5 5 0.4 -
    grok-4.5 2 6 0.3 - > 200000 4 12 0.6 -
    grok-4.6 2 6 0.5 - > 200000 4 12 1 -
    grok-4.7 2 6 0.5 - > 200000 4 12 1 -
    kimi-k2.6 0.95 4 0.16 -
    kimi-k2.7-code 0.95 4 0.19 -
    kimi-k2.7-code-highspeed 1.9 8 0.38 -
    kimi-k3 3 15 0.3 3
    kimi-k3.1-pro 2 10 0.2 2
    kimi-k3.1-pro-highspeed 4 20 0.2 4
    glm-4-32b-0414-128k 0.1 0.1 - -
    glm-4.5 0.6 2.2 0.11 0
    glm-4.5-air 0.2 1.1 0.03 0
    glm-4.5v 0.6 1.8 0.11 0
    glm-4.6 0.6 2.2 0.11 0
    glm-4.6v 0.3 0.9 0.05 0
    glm-4.7 0.6 2.2 0.11 0
    glm-4.7-flashx 0.07 0.4 0.01 0
    glm-5 1 3.2 0.2 0
    glm-5-turbo 1.2 4 0.24 0
    glm-5.1 1.4 4.4 0.26 0
    glm-5.2 1.4 4.4 0.26 0
    glm-5.3 1.4 4.4 0.26 0
    glm-5.3-flash 0.15 0.5 0.03 0
    glm-5.3-flashx 0.37 1.25 0.075 0
    glm-5.3-flashx-legal 0.37 1.25 0.075 0
    glm-5.4 1.4 4.4 0.26 0
    glm-5v-turbo 1.2 4 0.24 0
    deepseek-flash 0.15 0.6 0.003 -
    deepseek-v4-flash 0.15 0.6 0.003 -
    deepseek-v4-flash-vision-exp 0.15 0.6 0.003 -
    deepseek-v4-pro 0.66 1.98 0.022 -
    DeepSeek-Flash 0.15 0.6 0.003 -
    MiniMax-M2 0.3 1.2 - -
    MiniMax-M2.1 0.3 1.2 0.03 0.375
    MiniMax-M2.5 0.3 1.2 0.03 0.375
    MiniMax-M2.5-highspeed 0.6 2.4 0.03 0.375
    MiniMax-M2.7 0.3 1.2 0.06 0.375
    MiniMax-M2.7-highspeed 0.6 2.4 0.06 0.375
    MiniMax-M3 0.3 1.2 0.06 - > 512000 0.6 2.4 0.12 -
    MiniMax-M3.1-Flash 0.15 0.6 0.015 -
    MiniMax-M4 0.8 3.1 0.05 -
    MiniMax-M4-Highspeed 1.6 6.2 0.1 -
    ZHIPU/GLM-5.2 1.4 4.4 0.26 -
    ZHIPU/GLM-5.3 1.4 4.4 0.26 -
    deepseek-v4-flash-0731 0.44 1.32 0.044 -
    deepseek-v4.1-flash-1214 0.3 1.2 0.006 -
    glm-5.2-fast-preview 2.8 8.8 0.56 -
    glm-5.3-prime 2.8 8.8 0.56 -
    kimi-k3.1-pro-prime 4 20 0.2 -
    kimi/kimi-k3 3 15 0.3 -
    mindlab/macaron-v1-tall 0.45 2.6 0.08 0.08
    mindlab/macaron-v1.1-coding-venti 1.19 3.74 0.22 0.22
    mindlab/macaron-v1.1-venti 1.19 3.74 0.22 0.22
    mindlab/macaron-v1.1-venti-max 4 20 0.2 4
    mindlab/macaron-v1.1-venti-pro 2 10 0.1 0.1
    mindlab/macaron-v1.1-venti-ultra 4 20 0.2 4
    qwen-flash 0.05 0.4 0.01 0.0625 > 256000 0.25 2 0.05 0.3125
    qwen-flash-character 0.05 0.4 0.01 -
    qwen-max 1.6 6.4 0.32 -
    qwen-mt-flash 0.16 0.49 - -
    qwen-mt-lite 0.12 0.36 - -
    qwen-mt-plus 2.46 7.37 - -
    qwen-plus 0.4 1.2 0.08 0.5 > 256000 1.2 3.6 0.24 1.5
    qwen-plus-character 0.5 1.4 0.1 -
    qwen-plus-character-ja 0.5 1.4 0.1 -
    qwen-vl-ocr 0.07 0.16 - -
    qwen3-coder-flash 0.3 1.5 0.06 0.375 > 32000 0.5 2.5 0.1 0.625 > 128000 0.8 4 0.16 1 > 256000 1.6 9.6 0.32 2
    qwen3-omni-flash 0.43 1.66 - -
    qwen3-vl-30b-a3b 0.2 0.8 - -
    qwen3-vl-plus 0.2 1.6 0.04 0.25 > 32000 0.3 2.4 0.06 0.375 > 128000 0.6 4.8 0.12 0.75
    qwen3.5-122b-a10b 0.4 3.2 - -
    qwen3.5-27b 0.3 2.4 - -
    qwen3.5-35b-a3b 0.25 2 - -
    qwen3.5-397b-a17b 0.6 3.6 - -
    qwen3.5-flash 0.1 0.4 0.01 0.125
    qwen3.5-omni-flash 0.4 2.2 - -
    qwen3.5-omni-plus 1.4 8.3 - -
    qwen3.5-plus 0.4 2.4 - 0.5 > 256000 0.5 3 - 0.625
    qwen3.6-27b 0.6 3.6 - -
    qwen3.6-35b-a3b 0.375 2.25 - -
    qwen3.6-flash 0.25 1.5 0.025 0.3125 > 256000 1 4 0.1 1.25
    qwen3.6-plus 0.5 3 0.05 0.625 > 256000 2 6 0.2 2.5
    qwen3.7-flash 0.03 0.13 0.006 0.0375 > 32000 0.1 0.4 0.02 0.125 > 256000 0.2 0.8 0.04 0.25
    qwen3.7-max 2.5 7.5 0.5 3.125
    qwen3.7-plus 0.276 1.101 0.056 0.344 > 256000 0.826 3.301 0.166 1.032
    qwen3.8-flash 0.113 0.382 0.014 0.177
    qwen3.8-max 2 6 0.25 2.5
    qwen3.8-omni-flash 0.15 0.47 0.016 -
    qwen4-35b-a3b 0.06 0.36 0.003 0.075
    qwen4-max 1.413 4.24 0.071 1.767
    """
}
