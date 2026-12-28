// What the shared browser test (BBCGameKit/Web/test.mjs) needs to know about this game.
export default {
  // How far Harry must move along the floor, which is 152 wide. It has no mouse.
  stepRight: 8, stickRight: 10, mouse: false,
  saves: 'ChuckieEgg',
  // A new game, past its GET READY card, with the hens still far away.
  steady: 'webGame.game.test_set(2, 0)',
  keysSteady: true,        // before the arrow keys are tried too
  async play({ js, key, state, check, sleep }) {
    await js(this.steady);
    const y0 = await js('webGame.game.test_state(8)');
    await key('Space', ' ', true); await sleep(200);
    check('Space jumps', (await js('webGame.game.test_state(8)')) > y0);
    await key('Space', ' ', false);
    await js(this.steady);
    await key('ArrowLeft', 'ArrowLeft', true); await sleep(1300); await key('ArrowLeft', 'ArrowLeft', false);
    const s = await state();
    check('walking to an egg takes it', s.score >= 100 && s.aliens === 11, JSON.stringify(s));
    await js(this.steady + '; webGame.game.test_set(4, 3)');
    check('eating every egg moves on a level', (await state()).wave === 3);
  },
  goodScore: 'webGame.game.test_set(0, 30000); webGame.game.test_set(1, 0)',
  rumble: 'webGame.game.test_set(5, 0)',
  // Every frame of the forty minutes: up and down the ladders too, and a level finished every minute, on past level 9, when the duck is out.
  keepGoing: `if (g.test_state(4) === 1) {
    if (i % 3600 === 3000) g.test_set(3, 0);
    if (i % 140 === 20) { g.game_key(125, 0, 0); g.game_key(126, 1, 0); }
    if (i % 140 === 110) { g.game_key(126, 0, 0); g.game_key(125, 1, 0); }
  }
  if (i % 21600 === 10000) g.test_set(4, 1 + i / 21600 * 6 | 0);
  if (i % 21600 === 21000) g.test_set(1, 0);`,
};
