# LembreAI 0.7.0: candidato de validação
Base Android validada em aparelho: 0.6.13+19. O código de lembretes existente, as chaves do banco local, autenticação e faturamento não são substituídos. A categoria é um campo opcional no armazenamento existente. Edição de série diária é global, não conclusão por ocorrência. O alerta proativo é separado, opcional, inicial desativado, com horário/frequência limitados; ação abre o chat, não dispara criação sem confirmação.
## Aceite antes de distribuir
- Flutter: navegação e visual em claro/escuro, 320dp e fonte ampliada; chat, agenda, perfil, contatos de IA autorizados e migração de dados locais.
- Android: instalar 0.6.13 e anotar lembrete, série, foto não persistida e nome fictícios; instalar candidato com mesmo pacote/certificado sem remover o anterior e confirmar dados.
- Em aparelho e/ou emulador suportado: lembrete de um minuto sob tela bloqueada, série anual limitada a um agendamento por vez, reinício, economia, alteração/exclusão, permissão negada, fuso, proativo desligado e proativo opt-in no horário permitido.
- Encerrar o app pela interface é diferente de forçar parada nas configurações do Android; não prometer entrega após parada forçada.
- Não publicar enquanto a compatibilidade do APK e a aceitação de alertas não forem verificadas. Não há garantia de notificação, nem resposta por texto na própria notificação nesta versão.
## Pendências de escopo
Controles próprios de som/vibração, hábitos e metas persistentes, conquistas duráveis e criação por resposta direta ainda não fazem parte deste candidato.
