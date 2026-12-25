# Disk Lens

App nativo de macOS (Swift) para analisar, limpar e organizar o disco. Leia `docs/ESCOPO.md` e `docs/ARQUITETURA.md` antes de mudar algo.

- Projeto no ai-center: `disk-lens` (memórias e tarefas).
- Textos do app e documentos em português do Brasil.
- Atende macOS 14 ou mais novo, em Apple Silicon e Intel.
- Compilar só com as Command Line Tools, sem depender do Xcode. Testes com Swift Testing, porque XCTest não vem nelas.
- Compilar e abrir: `./build.sh`. Testar: `./test.sh`.
- Rodar todas as verificações do app: `./check.sh`. O GitHub roda isso e os testes em quatro Macs a cada PR.
- Conferir aprovar e reverter: `swift run DiskLens --teste-fluxo`, em uma pasta pessoal de mentira.
- Conferir a conversa: `swift run DiskLens --teste-conversa`, com uma OpenAI de mentira. Testes nunca chamam a OpenAI nem usam as Chaves.
- Conferir o MCP: `swift run DiskLens --teste-ponte`, pela ponte local e pela rede, em uma pasta pessoal de mentira. Rode `swift build` antes: ele usa o programa `disk-lens-mcp`.
- Conferir o visual sem abrir o app: `swift run DiskLens --fotos PASTA` desenha todas as telas.
- Imagens do README: `DISK_LENS_VERSAO=versão swift run DiskLens --demonstracao PASTA`, com um Mac inventado. Nunca usar telas com arquivos reais.
- Instalador: `./build.sh --dmg`, a partir da `main`. A versão fica em `VERSION`.
- Conferir a atualização: `./test-update.sh`. O app só aceita versão assinada com o mesmo certificado; mudar a assinatura ou o identificador deixa quem já instalou sem atualizações.
- Lógica em `Sources/DiskLensCore`, com teste; interface em `Sources/DiskLens`.

## Regras que não mudam

- Nenhuma mudança no disco sem aprovação da pessoa no app: item a item ou por uma regra que ela aprovou para aquele lugar.
- Regra automática só move arquivos novos, com histórico e desfazer. Nunca manda para a Lixeira sozinha.
- A IA e o MCP leem e propõem; nunca aprovam, executam ou ligam regras.
- Pasta criada por app recebe tag, mas não é movida nem renomeada.
- Remover é mandar para a Lixeira.
- Testes usam pastas temporárias, nunca arquivos reais da pessoa.
- O repositório é público: nada de endereços internos, tokens ou caminhos pessoais.
