# Arquitetura

A varredura e as telas já existem. Mudar, mandar para a Lixeira e reverter também. As regras automáticas também. O índice em SQLite e o FSEvents ainda são proposta.

## Partes

| Parte | Papel |
|---|---|
| `DiskLensCore` | Varredura, índice, regras, planos e histórico. Sem interface, para poder ser testado. |
| `DiskLens` | App em SwiftUI e AppKit. É o único que tem permissão no disco e que executa mudanças. |
| `disk-lens-mcp` | Ponte MCP: recebe os pedidos da IA e repassa ao app por um socket local. |
| Plugin e extensão do Claude | Ligam o Claude Code e a aba Chat à ponte MCP que vem no app. |

A ponte não lê o disco. Assim, a permissão fica só com o app e toda mudança passa pela mesma tela de aprovação.

## Varredura

- **Estimativa:** `statfs`, que informa itens e espaço em uso no volume.
- **Percurso:** `getattrlistbulk`, que traz os metadados de muitos itens por chamada, com várias pastas em paralelo.
- **Paralelismo:** seis linhas de trabalho. Medido em um M5, usar mais não acelerou.
- **Tempo medido:** 1,07 milhão de itens em 4 a 6 segundos (dezembro de 2026, Apple M5, com parte já na memória do sistema). Meta: até 10 segundos por milhão de itens.
- **Índice:** SQLite local.
- **Atualização:** FSEvents, para reler só o que mudou.

## Cuidados com o tamanho

- Contar uma só vez arquivos com hard link.
- Clones do APFS dividem o mesmo espaço: apagar um pode não liberar nada.
- Mostrar o espaço alocado, não só o tamanho lógico.
- Arquivos que estão só no iCloud não podem ser baixados por causa da análise.
- Não seguir links simbólicos nem entrar em outros volumes sem pedido.

## Busca, arquivos grandes e antigos

- A busca acha pastas no mapa que já está na memória e arquivos pelo Spotlight, só pelo nome e só nos lugares da pessoa. O texto digitado é escapado: nunca vira comando da busca.
- O scan guarda um a um os arquivos soltos nos lugares principais e os de 100 MB ou mais.
- "Sem uso" é não ter mudado, não ter sido aberto e não ter chegado na pasta há mais de 6 meses. A data de modificação sozinha engana: um arquivo baixado hoje pode trazer uma data antiga.
- Ficam de fora os arquivos dentro de apps, projetos, bibliotecas e os que estão só na nuvem.
- São arquivos da pessoa, então não entram na conta do espaço que dá para limpar.

## Mudanças no disco

- `SafetyGuard` confere cada item logo antes de mexer: dentro da pasta pessoal, sem atalho no caminho, sem ter mudado desde a análise, fora de pastas de apps e do sistema. Da Biblioteca, só saem caches de apps fechados que não são da Apple.
- Mover usa `renamex_np` com `RENAME_EXCL`: nunca sobrescreve. Se o nome já existe, vira "nota 2.pdf".
- A pessoa pode aprovar só parte de uma sugestão. Item que aparece depois na lista nunca entra marcado.
- O registro é gravado antes da mudança, em SQLite. Se o app parar no meio, ao abrir ele olha o disco e acerta o registro.
- Tag é somada às que o item já tem, no atributo `_kMDItemUserTags`, que o Finder e o Spotlight leem. Reverter tira só a que o app colocou, mesmo se o app ou a pessoa já mudou o arquivo de pasta: o sistema informa onde está o mesmo arquivo.
- Ao voltar para a janela ou trocar de tela, e a cada 5 segundos em Tags e Revisar, o app relê as tags e tira das sugestões o que não está mais no lugar. Não refaz a análise do disco.
- Reverter confere se é o mesmo arquivo e devolve ao lugar. Só apaga pastas que o próprio app criou e que estejam vazias.

## Regras automáticas

- `AutoRule` guarda o lugar, os tipos e a hora da aprovação, no mesmo SQLite do histórico. Só a tela de aprovação grava; a IA e o MCP não têm caminho até aqui.
- Novo é o que entrou na pasta depois da aprovação, pela data em que o item foi adicionado, não pela data do arquivo.
- `FolderWatcher` recebe um aviso do sistema quando algo entra ou sai da pasta. Olha só a pasta, sem as subpastas, por isso não usa FSEvents.
- O arquivo só é movido depois de 1 minuto sem mudar, com conteúdo e sem pedaço de download ao lado.
- Muitos programas leem o arquivo e o soltam, então "ninguém está segurando" não basta. O app também olha as travas do Office e do LibreOffice e a data em que a pessoa abriu o arquivo: espera meia hora, ou até 8 horas enquanto houver um programa aberto que edite aquele tipo. Só conta quem edita: o macOS diz quais programas editam um tipo e quais só mostram.
- O app relê a regra logo antes de mover: desligar ou pausar vale na hora.
- Arquivo que o app já moveu uma vez não é movido de novo pela regra. O que a regra tentou e não conseguiu fica no histórico, com o motivo.

## Análise profunda

- `DeepAnalyzer` só entra nas pastas marcadas, sem seguir atalhos, sem baixar nada da nuvem e sem abrir apps, projetos ou pastas escondidas.
- **Cópias:** mesmo tamanho, depois começo e fim, depois SHA-256 do conteúdo inteiro. Hard link não é cópia. Clone do APFS aparece como "não libera espaço".
- Cada repetido leva a cópia que fica em `ChangeRequest.twin`. O `SafetyGuard` recusa se ela sumiu ou mudou, e a conferência recusa se as duas estiverem marcadas para sair.
- **Assunto:** lê o começo de PDFs e textos, só na memória. Precisa de três pistas diferentes ou de um nome da pessoa citado duas vezes; na dúvida, não sugere.

## MCP

- **Ferramentas:** `resumo_do_disco`, `buscar_no_disco`, `maiores_arquivos` e `propor_mudancas`. Não existe ferramenta para aprovar, executar, apagar ou ligar regras.
- `MCPServer` cuida do protocolo e atende a versão atual (2026-07-28, sem aperto de mão) e as anteriores. `ToolDesk` atende as ferramentas, dentro do que a pessoa liberou em "O que a IA vê".
- **Códigos:** a IA propõe com os códigos de um resumo. Eles só valem para aquele resumo: depois de outra análise, "a3" pode ser outro arquivo.
- **Ponte local:** `disk-lens-mcp`, dentro do app, fala com ele por um socket em Application Support, só do mesmo usuário. O plugin do Claude, em `plugin/`, só chama essa ponte. O arquivo `.claude-plugin/marketplace.json` deixa instalar direto deste repositório.
- **Aba Chat do app do Claude:** não roda servidores locais de plugins, então usa uma extensão `.mcpb`. `extension/build.sh` gera o arquivo a cada compilação e o guarda dentro do app. Ela leva só o manifesto, o ícone e o mesmo script do plugin: a ponte é sempre a do app instalado, sem outro programa para assinar.
- **Rede:** `NetworkServer`, na porta 8717, para o ai-center. Só um IP particular escolhido pela pessoa conecta, com token guardado nas Chaves. Recusa pedidos de navegador e bloqueia por um minuto depois de dez tokens errados.
- A rede não é criptografada. Por isso a tela pede rede própria ou VPN. TLS com certificado próprio exigiria configurar cada cliente.
- Tudo começa desligado. Nomes de arquivos são dados, nunca instruções para a IA.

## IA na nuvem

- **ChatGPT:** "Sign in with ChatGPT", fluxo da OpenAI para apps abertos que rodam na máquina da pessoa, em `Sources/DiskLensCore/ChatGPT`. OAuth com PKCE e retorno só em `127.0.0.1`, sem chave no app. O app confere a assinatura da identidade e renova a sessão um pedido de cada vez. Está em prévia: a documentação da OpenAI pode mudar.
- **Claude:** a Anthropic não permite login do claude.ai em apps de terceiros. Por isso ele entra pelo plugin e pela ponte MCP, dentro do app do próprio Claude.
- As credenciais ficam nas Chaves do macOS, nunca em arquivo ou no repositório.
- O agente roda no app; só o modelo fica na nuvem. Ele recebe um resumo das pastas, não o índice inteiro.
- `DiskBriefing` monta o resumo conforme "O que a IA vê" e dá um código curto a cada item. A IA responde só com esses códigos, nunca com caminhos: o que não está na lista é descartado.
- Proposta da IA vira sugestão em Revisar e passa pela mesma conferência das outras. Continua lá quando o disco é analisado de novo.
- As sugestões automáticas usam o mesmo resumo e as mesmas instruções da Conversa, no máximo uma vez por dia.
- A conversa fica na memória e some ao fechar o app. O resumo vai como mensagem, não como instrução.
- A conexão fica isolada, para poder trocar de provedor depois.

## Atualizações

- `Updates` consulta a lista de versões do repositório, sem cookies nem dados da pessoa. `AppRelease` só aceita arquivos do próprio repositório.
- `AppUpdate` copia a versão nova para o lado do app, confere e troca os dois de uma vez (`RENAME_SWAP`). Se algo falhar antes, o app atual continua intacto. O antigo vai para a Lixeira.
- **Confiança:** a versão nova precisa atender à mesma exigência de assinatura da instalada: o mesmo identificador e o mesmo certificado. Invadir o GitHub não basta para trocar o app de ninguém.
- **A chave de assinatura não pode ser perdida.** Sem ela, quem já instalou não recebe mais atualizações e precisa baixar de novo.
- Também são recusadas: versão mais velha, versão diferente da anunciada, arquivo alterado e app sem certificado.
- O instalador leva Apple Silicon e Intel no mesmo programa. Cada Mac usa só a sua parte.

## Testes

- Swift Testing, com o caminho do framework das Command Line Tools informado ao `swift test`.
- Sempre em pastas temporárias.
- O GitHub roda tudo a cada PR, no macOS 26 e no 15, em Apple Silicon e em Intel. Também gera o instalador e testa a troca de versão, com um certificado que só existe naquela máquina. Nada é publicado de lá: a chave de assinatura não sai do Mac de quem mantém o projeto.

## Em aberto


- **Lado do ai-center:** ele ainda não chama servidores MCP de fora; falta um conector no projeto dele.
- **Assinatura:** certificado local para uso próprio; distribuir para outras pessoas pede conta de desenvolvedor da Apple.
- **Índice:** hoje o mapa fica na memória e é refeito quando o app abre.
