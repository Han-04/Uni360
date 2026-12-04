import assert from 'node:assert/strict';
import test from 'node:test';
import { classifyQuestion, model, parseQuestion } from './assistant.ts';

test('the assistant accepts a short question and known topics only', () => {
  assert.equal(parseQuestion({ question: 'Where is my report?', topics: ['admin'] }), null);
  assert.equal(parseQuestion({ question: 'a'.repeat(241), topics: ['tracking'] }), null);
  assert.deepEqual(parseQuestion({ question: '  Status laporan?  ', topics: ['tracking', 'tracking'] }), {
    question: 'Status laporan?',
    topics: ['tracking'],
  });
});

test('the model request has zero-price routing and only returns an allowed topic', async () => {
  const input = parseQuestion({ question: 'Bagaimana semak laporan saya?', topics: ['report', 'tracking'] })!;
  const intent = await classifyQuestion(input, {
    apiKey: 'test',
    request: async (_, options) => {
      const body = JSON.parse(options!.body as string);
      assert.equal(body.model, model);
      assert.deepEqual(body.provider, {
        data_collection: 'deny',
        max_price: { prompt: 0, completion: 0, request: 0 },
      });
      assert.equal(body.messages[1].content, input.question);
      return Response.json({ choices: [{ message: { content: 'tracking' } }] });
    },
  });
  assert.equal(intent, 'tracking');
  assert.equal(await classifyQuestion(input, {
    apiKey: 'test',
    request: async () => Response.json({ choices: [{ message: { content: 'dispatch' } }] }),
  }), null);
  assert.equal(await classifyQuestion(input, {
    apiKey: 'test',
    request: async () => new Response(null, { status: 429 }),
  }), null);
});
