# Arquitetura

A varredura e as telas já existem. Mudar, mandar para a Lixeira e reverter também. As regras automáticas também. O índice em SQLite, o FSEvents e as sugestões automáticas da IA ainda são proposta.

## Partes

| Parte | Papel |
|---|---|
| `DiskLensCore` | Varredura, índice, regras, planos e histórico. Sem interface, para poder ser testado. |
| `DiskLens` | App em SwiftUI e AppKit. É o único que tem permissão no disco e que executa mudanças. |
| `disk-lens-mcp` | Ponte MCP: recebe os pedidos da IA e repassa ao app por um socket local. |
| Plugin do Claude | Instala a ponte MCP e traz instruções de uso. |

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
- O arquivo só é movido depois de 1 minuto sem mudar, com conteúdo, sem pedaço de download ao lado e sem outro programa com ele aberto.
- O app relê a regra logo antes de mover: desligar ou pausar vale na hora.
- Arquivo que o app já moveu uma vez não é movido de novo pela regra. O que a regra tentou e não conseguiu fica no histórico, com o motivo.

## MCP

- **Leitura:** resumo do disco, pastas, maiores itens, busca.
- **Proposta:** plano de limpeza, de organização ou de tags.
- **Fora do MCP:** aprovar, executar e apagar.
- Nomes de arquivos são dados, nunca instruções para a IA.
- Por padrão a IA recebe só metadados. Conteúdo, apenas nas pastas liberadas.

## IA na nuvem

- **ChatGPT:** "Sign in with ChatGPT", fluxo da OpenAI para apps abertos que rodam na máquina da pessoa, em `Sources/DiskLensCore/ChatGPT`. OAuth com PKCE e retorno só em `127.0.0.1`, sem chave no app. O app confere a assinatura da identidade e renova a sessão um pedido de cada vez. Está em prévia: a documentação da OpenAI pode mudar.
- **Claude:** a Anthropic não permite login do claude.ai em apps de terceiros. Por isso ele entra pelo plugin e pela ponte MCP, dentro do app do próprio Claude.
- As credenciais ficam nas Chaves do macOS, nunca em arquivo ou no repositório.
- O agente roda no app; só o modelo fica na nuvem. Ele recebe um resumo das pastas, não o índice inteiro.
- `DiskBriefing` monta o resumo conforme "O que a IA vê" e dá um código curto a cada item. A IA responde só com esses códigos, nunca com caminhos: o que não está na lista é descartado.
- Proposta da IA vira sugestão em Revisar e passa pela mesma conferência das outras.
- A conversa fica na memória e some ao fechar o app. O resumo vai como mensagem, não como instrução.
- A conexão fica isolada, para poder trocar de provedor depois.

## Testes

- Swift Testing, com o caminho do framework das Command Line Tools informado ao `swift test`.
- Sempre em pastas temporárias.

## Em aberto


- **Conexão com o ai-center:** ele roda em outra máquina e não alcança uma ponte local. As opções são o app oferecer MCP pela rede com token ou o app se conectar ao ai-center.
- **Assinatura:** certificado local para uso próprio; distribuir para outras pessoas pede conta de desenvolvedor da Apple.
- **Índice:** hoje o mapa fica na memória e é refeito quando o app abre.
