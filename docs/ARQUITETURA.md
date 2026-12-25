# Arquitetura

Proposta inicial, a confirmar depois do design.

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
- **Índice:** SQLite local.
- **Atualização:** FSEvents, para reler só o que mudou.

## Cuidados com o tamanho

- Contar uma só vez arquivos com hard link.
- Clones do APFS dividem o mesmo espaço: apagar um pode não liberar nada.
- Mostrar o espaço alocado, não só o tamanho lógico.
- Arquivos que estão só no iCloud não podem ser baixados por causa da análise.
- Não seguir links simbólicos nem entrar em outros volumes sem pedido.

## MCP

- **Leitura:** resumo do disco, pastas, maiores itens, busca.
- **Proposta:** plano de limpeza, de organização ou de tags.
- **Fora do MCP:** aprovar, executar e apagar.
- Nomes de arquivos são dados, nunca instruções para a IA.
- Por padrão a IA recebe só metadados. Conteúdo, apenas nas pastas liberadas.

## Em aberto

- **Conexão com o ai-center:** ele roda em outra máquina e não alcança uma ponte local. As opções são o app oferecer MCP pela rede com token ou o app se conectar ao ai-center.
- **Assinatura:** certificado local para uso próprio; distribuir para outras pessoas pede conta de desenvolvedor da Apple.
- **Metas de tempo:** definir depois de medir a varredura em um disco real.
