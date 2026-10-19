# ClaudeBar

App de barra de menu do macOS que mostra o uso do Claude.

- **Limites do plano**: sessão de 5h e semana, com horário de reset (mesmo dado do `/usage` do Claude Code).
- **Claude Code**: tokens e custo estimado por projeto, lidos dos logs em `~/.claude/projects`.
- **API (console)**: gasto real via Cost API, com uma Admin API key (só para organizações).

## Instalar

Precisa do Swift (Command Line Tools); o Xcode não é necessário.

```sh
./build.sh
```

Compila, monta o `ClaudeBar.app`, instala em `/Applications` e abre.

## Notas

- O login do Claude Code é lido do Keychain (`Claude Code-credentials`); a Admin key fica em `ClaudeBar-admin-key`. Nada disso vai para o repositório.
- O endpoint de limites não é oficial e pode mudar.
- Preços usados na estimativa: `Sources/ClaudeBar/Pricing.swift`.
