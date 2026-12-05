import { describe, expect, it } from 'vitest';
import { agree, inclusiveForm, resolveInclusive } from '../src/lib/grammar.ts';

describe('Accords grammaticaux selon le pronom', () => {
  it('accorde au masculin, au féminin et en inclusif', () => {
    expect(agree('il', 'curieux de tout', 'curieuse de tout')).toBe('curieux de tout');
    expect(agree('elle', 'curieux de tout', 'curieuse de tout')).toBe('curieuse de tout');
    expect(agree('iel', 'curieux de tout', 'curieuse de tout')).toBe('curieux·se de tout');
  });

  it('construit des formes inclusives lisibles', () => {
    expect(inclusiveForm('débordant d’imagination', 'débordante d’imagination')).toBe('débordant·e d’imagination');
    expect(inclusiveForm('tranquille', 'tranquille')).toBe('tranquille');
    expect(inclusiveForm('casanier', 'casanière')).toBe('casanier·ère');
    expect(inclusiveForm('un peu boudeur', 'un peu boudeuse')).toBe('un peu boudeur·se');
    expect(inclusiveForm('né', 'née')).toBe('né·e');
  });

  it('résout les formes inclusives du catalogue', () => {
    expect(resolveInclusive('je me suis prélassé·e', 'elle')).toBe('je me suis prélassée');
    expect(resolveInclusive('je me suis prélassé·e', 'il')).toBe('je me suis prélassé');
    expect(resolveInclusive('heureux·se', 'elle')).toBe('heureuse');
    expect(resolveInclusive('Copain·ine', 'elle')).toBe('Copine');
    expect(resolveInclusive('bercé·e', 'iel')).toBe('bercé·e');
  });
});
