/* Conta do Depois das Dez: conexão com o banco e liberação dos níveis comprados.
   A chave abaixo é pública por natureza: quem protege os dados são as regras do banco (supabase/ddd_contas_e_jogos.sql). */
const DDD = (() => {
  const BASE = new URL('..', document.currentScript.src).href; // raiz do portal
  const SESSAO = 'ddd:sessao', CARTAS = 'ddd:cartas:';
  const ler = k => { try { return localStorage.getItem(k); } catch (e) { return null; } };
  let pronto;

  // só baixa a biblioteca quando alguém precisa dela: quem joga o nível grátis não paga esse peso
  function cliente() {
    return pronto = pronto || new Promise((ok, erro) => {
      const criar = () => ok(supabase.createClient('https://xheqlilvylkoxefepbmn.supabase.co', 'sb_publishable_p3e8yR4O_YxZ3m9YtJ1Bng_URr0STUY', { auth: { storageKey: SESSAO } }));
      if (window.supabase) return criar();
      const s = document.createElement('script');
      s.src = BASE + 'js/supabase.js'; s.onload = criar; s.onerror = erro;
      document.head.append(s);
    });
  }

  function esquecerCartas() {
    try { Object.keys(localStorage).filter(k => k.startsWith(CARTAS)).forEach(k => localStorage.removeItem(k)); } catch (e) {}
  }

  // Destrava os níveis comprados: na hora com a cópia do aparelho (vale sem internet) e confere no banco em seguida.
  // naInicial() diz se dá para recarregar sem derrubar uma partida.
  function destravar(jogo, niveis, naInicial) {
    const voltar = document.querySelector('a.voltar');
    if (voltar && ler(SESSAO)) { voltar.href = BASE + 'conta/'; voltar.textContent = '← Meus jogos'; }
    const guardado = ler(CARTAS + jogo);
    if (guardado) JSON.parse(guardado).forEach(n => Object.assign(niveis[n.nivel], n.conteudo, { bloqueado: false }));
    if (!guardado && !ler(SESSAO)) return;
    conferir(jogo, guardado, naInicial).catch(() => {}); // sem internet: segue com o que tem
  }
  async function conferir(jogo, guardado, naInicial) {
    let novo = null;
    if (ler(SESSAO)) {
      const { data, error } = await (await cliente()).from('ddd_niveis').select('nivel,conteudo').eq('jogo', jogo).order('nivel');
      if (error) return;
      if (data.length) novo = JSON.stringify(data);
    }
    if (novo === guardado) return;
    if (novo) localStorage.setItem(CARTAS + jogo, novo); else localStorage.removeItem(CARTAS + jogo);
    if (naInicial()) location.reload();
  }

  return { cliente, destravar, esquecerCartas, BASE };
})();
