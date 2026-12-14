# thefuck's alias init is slow: defer it to the first use.
fuck() { unfunction fuck; eval "$(thefuck --alias)"; fuck "$@"; }
