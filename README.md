# Afinador do Rockstar

Afinador de bateria com microfone ao vivo, medidor analógico, leitura por parafuso e sugestões de nota por estilo.

- App: https://luizpiovesana-mkt.github.io/afinador/
- Tudo está em `index.html`. O áudio é processado no aparelho e não é enviado a lugar nenhum.
- Site publicado a partir da branch `gh-pages`, igual à `main`.
- Ao mudar o app, aumente o número do cache em `sw.js`.

## App de Mac

`mac/` tem o app nativo, que lê todas as entradas da interface de áudio. O GitHub compila, testa e publica em [Releases](https://github.com/luizpiovesana-mkt/afinador/releases/tag/mac) a cada mudança. Para compilar localmente: `mac/build.sh`.
