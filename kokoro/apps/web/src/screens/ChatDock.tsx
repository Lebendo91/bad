import type { ChatActionView, MessageView } from '@kokoro/shared';
import { type FormEvent, type KeyboardEvent, type ReactNode, useEffect, useRef, useState } from 'react';
import { aiFailureText } from '../lib/chat.ts';
import { useChat } from '../lib/chatStore.ts';
import { useApp } from '../lib/store.ts';
import { ArtworkImage } from '../ui/ArtworkImage.tsx';
import { EXPRESSION_EMOJI } from '../ui/expressions.ts';
import { actionNarration } from '../ui/items.ts';
import { Button, ErrorText } from '../ui/kit.tsx';

const MAX_LENGTH = 500;

/**
 * Conversation : un volet qui laisse le monde visible (à côté sur grand écran, en dessous sur mobile).
 * Les réponses écrites à l'avance (IA absente ou indisponible) sont signalées comme telles.
 */
export function ChatDock() {
  const character = useApp((s) => s.character);
  const ai = useApp((s) => s.ai);
  const { messages, failures, actions, sending, pendingUser, draft, error } = useChat();
  const setOpen = useChat((s) => s.setOpen);
  const send = useChat((s) => s.send);
  const [text, setText] = useState('');
  const listRef = useRef<HTMLDivElement>(null);
  const inputRef = useRef<HTMLTextAreaElement>(null);

  useEffect(() => {
    inputRef.current?.focus();
  }, []);

  // Suit le bas de la conversation quand du contenu arrive (nouveau message, texte en streaming).
  const lastHeight = useRef(0);
  useEffect(() => {
    const list = listRef.current;
    if (!list || list.scrollHeight === lastHeight.current) return;
    lastHeight.current = list.scrollHeight;
    list.scrollTop = list.scrollHeight;
  });

  if (!character) return null;
  const asleep = character.activity.kind === 'sleep' || character.activity.kind === 'nap';

  const submit = (event?: FormEvent) => {
    event?.preventDefault();
    if (!text.trim() || sending) return;
    void send(text);
    setText('');
  };
  const onKeyDown = (event: KeyboardEvent<HTMLTextAreaElement>) => {
    if (event.key === 'Enter' && !event.shiftKey && !event.nativeEvent.isComposing) submit(event);
  };

  return (
    <section
      aria-label={`Conversation avec ${character.name}`}
      className="z-20 flex h-[46%] shrink-0 flex-col rounded-t-[2rem] bg-cream-50/95 shadow-float backdrop-blur md:h-full md:w-[380px] md:rounded-none md:rounded-l-[2rem]"
    >
      <header className="flex items-center justify-between px-5 pt-3 pb-1">
        <h2 className="font-extrabold">Discuter avec {character.name}</h2>
        <Button variant="ghost" className="px-3" onClick={() => setOpen(false)} aria-label="Fermer la conversation">
          ✕
        </Button>
      </header>
      {!ai?.configured && (
        <p className="mx-5 mb-1 rounded-2xl bg-lavender-100 px-3 py-1.5 text-xs font-bold text-lavender-500">
          Sans IA sur ce serveur, {character.name} ne peut pas parler librement : {character.identity.pronoun} réagit par des gestes écrits à l'avance.
        </p>
      )}

      <div ref={listRef} className="flex-1 space-y-2 overflow-y-auto px-5 py-2" aria-live="polite" aria-relevant="additions">
        {messages.length === 0 && !pendingUser && <p className="py-6 text-center text-sm text-ink-soft">Dis-lui bonjour !</p>}
        {messages.map((m) => (
          <Message key={m.id} message={m} failure={failures[m.id] ?? null} action={actions[m.id] ?? null} name={character.name ?? ''} />
        ))}
        {pendingUser && <Bubble mine>{pendingUser}</Bubble>}
        {draft !== null && (
          <Bubble>
            {draft ? (
              <>
                {draft.trim()}
                <span className="ml-0.5 inline-block animate-pulse" aria-hidden>
                  ▍
                </span>
              </>
            ) : (
              <span className="inline-flex gap-1">
                <span className="sr-only">{character.name} réfléchit…</span>
                <Dot delay={0} />
                <Dot delay={150} />
                <Dot delay={300} />
              </span>
            )}
          </Bubble>
        )}
      </div>

      <div className="px-5">
        <ErrorText>{error}</ErrorText>
      </div>
      <form onSubmit={submit} className="flex items-end gap-2 p-3">
        <label className="sr-only" htmlFor="chat-input">
          Ton message
        </label>
        <textarea
          id="chat-input"
          ref={inputRef}
          rows={1}
          maxLength={MAX_LENGTH}
          value={text}
          onChange={(e) => setText(e.target.value)}
          onKeyDown={onKeyDown}
          placeholder={asleep ? `${character.name} dort… lui parler va l'éveiller doucement` : `Écris à ${character.name}…`}
          className="max-h-28 min-h-11 flex-1 resize-none rounded-3xl border-2 border-lavender-100 bg-white px-4 py-2.5 text-ink outline-none focus:border-lavender-300"
        />
        <Button type="submit" disabled={sending || !text.trim()} className="h-11 px-4" aria-label="Envoyer">
          {sending ? '…' : '➤'}
        </Button>
      </form>
      {text.length > MAX_LENGTH - 80 && (
        <p className="-mt-2 px-6 pb-2 text-right text-xs text-ink-soft">
          {text.length}/{MAX_LENGTH}
        </p>
      )}
    </section>
  );
}

function Message({ message, failure, action, name }: { message: MessageView; failure: string | null; action: ChatActionView | null; name: string }) {
  if (message.role === 'user') return <Bubble mine>{message.content}</Bubble>;
  if (message.role !== 'character') return null;
  const scripted = message.source === 'script';
  const narration = action ? actionNarration(action, name) : null;
  return (
    <Bubble expression={message.expression ? EXPRESSION_EMOJI[message.expression] : undefined} scripted={scripted}>
      {message.content}
      {message.artwork && (
        <span className="mt-2 block rounded-lg bg-[#e9d3b0] p-1">
          <ArtworkImage artwork={message.artwork} className="w-full" />
        </span>
      )}
      {narration && (
        <span className={`mt-1 block text-[0.75rem] font-bold not-italic ${action?.executed ? 'text-lavender-500' : 'text-ink-soft'}`}>
          <span aria-hidden>{narration.icon}</span> {narration.text}
        </span>
      )}
      {scripted && (
        <span className="mt-1 block text-[0.7rem] font-bold not-italic text-lavender-500">
          Réaction écrite à l'avance · {aiFailureText(failure) ?? 'sans IA'}
        </span>
      )}
    </Bubble>
  );
}

function Bubble({ mine = false, scripted = false, expression, children }: { mine?: boolean; scripted?: boolean; expression?: string; children: ReactNode }) {
  return (
    <div className={`flex items-end gap-1.5 ${mine ? 'justify-end' : 'justify-start'}`}>
      {!mine && (
        <span aria-hidden className="w-5 text-center">
          {expression ?? ''}
        </span>
      )}
      <p
        className={`max-w-[80%] whitespace-pre-wrap break-words rounded-3xl px-4 py-2 text-[0.95rem] leading-snug shadow-soft ${
          mine ? 'rounded-br-md bg-rose-400 text-white' : `rounded-bl-md bg-white text-ink ${scripted ? 'italic' : ''}`
        }`}
      >
        {children}
      </p>
    </div>
  );
}

function Dot({ delay }: { delay: number }) {
  return <span aria-hidden className="inline-block size-1.5 animate-bounce rounded-full bg-ink-soft" style={{ animationDelay: `${delay}ms` }} />;
}
