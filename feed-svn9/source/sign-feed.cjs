'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const [, , action, secretPath, feedDir] = process.argv;
if (!['generate', 'sign'].includes(action) || !secretPath || !feedDir) {
    throw new Error('Provide generate or sign, a private key path, and a public feed directory.');
}

const privatePath = path.resolve(secretPath);
const destination = path.resolve(feedDir);
const relative = path.relative(destination, privatePath);
if (!relative || (!relative.startsWith('..' + path.sep) && !path.isAbsolute(relative))) {
    throw new Error('Keep the signing key outside the feed directory.');
}

if (action === 'generate' && !fs.existsSync(privatePath)) {
    const { privateKey } = crypto.generateKeyPairSync('ed25519');
    fs.writeFileSync(privatePath, privateKey.export({ format: 'pem', type: 'pkcs8' }), {
        flag: 'wx',
        mode: 0o600,
    });
}
assert(fs.lstatSync(privatePath).isFile(), 'Signing key must be a regular file.');
const privateKey = crypto.createPrivateKey(fs.readFileSync(privatePath));
const publicKey = crypto.createPublicKey(privateKey);
assert.equal(publicKey.asymmetricKeyType, 'ed25519');
const rawPublic = Buffer.from(publicKey.export({ format: 'jwk' }).x, 'base64url');
assert.equal(rawPublic.length, 32);

// The usign envelope contains the Ed identifier, eight-byte key ID and raw bytes.
// Node handles standard Ed25519 signing and verification.
const fingerprint = crypto.createHash('sha256').update(rawPublic).digest().subarray(0, 8);
const prefix = Buffer.concat([Buffer.from('Ed'), fingerprint]);
const envelope = (label, bytes) =>
    'untrusted comment: ' + label + ' ' + fingerprint.toString('hex') + '\n'
    + Buffer.concat([prefix, bytes]).toString('base64') + '\n';
const pub = envelope('public key', rawPublic);
fs.mkdirSync(destination, { recursive: true });
const pubPath = path.join(destination, 'fx4k-svn9.pub');
if (fs.existsSync(pubPath)) {
    assert.equal(fs.readFileSync(pubPath, 'ascii'), pub, 'The existing feed uses a different public key.');
} else {
    fs.writeFileSync(pubPath, pub, { flag: 'wx' });
}

if (action === 'sign') {
    const index = fs.readFileSync(path.join(destination, 'Packages'));
    assert(index.length > 0 && index.length <= 16384, 'Unexpected feed index size.');
    const signature = crypto.sign(null, index, privateKey);
    assert.equal(signature.length, 64);
    assert(crypto.verify(null, index, publicKey, signature));
    fs.writeFileSync(path.join(destination, 'Packages.sig'), envelope('signed by key', signature));
}
process.stdout.write('SVN 9 public key fingerprint ' + fingerprint.toString('hex') + '\n');
