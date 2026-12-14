# Paths (same defaults as lib/common.sh)
DF_DIR=${DOTFILES_DIR:-$HOME/.dotfiles}
DF_CONFIG=${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles
DF_TOKENS=${DOTFILES_TOKENS_FILE:-$HOME/.dotfiles-tokens}

# What to load comes from the enabled modules (see `dotfiles modules`)
source "$DF_DIR/zsh/loader.zsh"
_df_load_plan

# Powerlevel10k instant prompt (must stay near the top, only with the p10k module)
if [[ -n $_df_theme && -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

# Oh My Zsh
export ZSH="${ZSH:-$HOME/.oh-my-zsh}"
ZSH_THEME=$_df_theme
source "$ZSH/oh-my-zsh.sh"

# PATH and environment
export PATH="$DF_DIR/bin:$HOME/bin:$HOME/.local/bin:$PATH"
export LESS='-R -F -X'
export LESSCHARSET='utf-8'
export HOMEBREW_NO_AUTO_UPDATE=true

# Tokens live outside the repo (dotfiles var ...)
[[ -f $DF_TOKENS ]] && source "$DF_TOKENS"

# Enabled alias/function modules, then the dotfiles wrapper
for _df_f in $_df_sources; do [[ -f $DF_DIR/$_df_f ]] && source "$DF_DIR/$_df_f"; done
source "$DF_DIR/ext/dotfiles.zsh"
[[ -f $DF_DIR/ssh/aliases.zsh ]] && source "$DF_DIR/ssh/aliases.zsh"

# Tool init, in manifest order (fzf before atuin so atuin owns Ctrl-R)
for _df_f in $_df_inits; do source "$_df_f"; done
unset _df_f

[[ -n $_df_theme && -f ~/.p10k.zsh ]] && source ~/.p10k.zsh

# Machine-specific overrides, always last
[[ -f ~/.zshrc.local ]] && source ~/.zshrc.local
