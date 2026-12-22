/**
 * Puts the hashes of the built site's inline scripts and styles into the
 * Content Security Policy in its .htaccess.
 *
 * The theme's policy (_includes/csp/policy.txt in the theme, set up by csp:
 * in _data/config.yml) ends script-src with 'inline-script-hashes' and
 * style-src with 'inline-style-hashes', because Jekyll can't hash. This
 * replaces them with a 'sha256-...' source for each different inline
 * <script> (the ?embed check, the import map, the analytics snippet) and
 * <style> (_includes/custom-head.html) in the built pages. Without it the
 * browser would block them.
 *
 * Run it on the built site, after every build (build-branch.sh does):
 *   node _scripts/csp-hashes.js _site
 *
 * Exit status: 0 if the hashes were written, or there's no policy; 1 if
 * the site or its .htaccess is missing.
 */

'use strict';

const fs = require( 'fs' );
const path = require( 'path' );
const crypto = require( 'crypto' );

const site = process.argv[2];
if ( ! site || ! fs.existsSync( path.join( site, 'index.html' ) ) ) {
    console.error( 'csp-hashes: give the built site\'s folder, e.g. node _scripts/csp-hashes.js _site' );
    process.exit( 1 );
}
const htaccess = path.join( site, '.htaccess' );
if ( ! fs.existsSync( htaccess ) ) {
    console.error( 'csp-hashes: ' + htaccess + ' is missing' );
    process.exit( 1 );
}
let rules = fs.readFileSync( htaccess, 'utf8' );
if ( ! rules.includes( "'inline-script-hashes'" ) && ! rules.includes( "'inline-style-hashes'" ) ) {
    console.log( 'csp-hashes: no Content Security Policy to update' );
    process.exit( 0 );
}

/**
 * The HTML files in a folder and its subfolders
 * @param {string} dir
 * @return {string[]}
 */
function htmlFiles( dir ) {
    return fs.readdirSync( dir, { withFileTypes: true } ).flatMap( entry => {
        const file = path.join( dir, entry.name );
        return entry.isDirectory() ? htmlFiles( file ) : ( entry.name.endsWith( '.html' ) ? [ file ] : [] );
    });
}

/**
 * The CSP source for some inline content: the browser hashes the element's
 * text as it is in the page, with line endings as \n
 * @param {string} text
 * @return {string}
 */
function source( text ) {
    return "'sha256-" + crypto.createHash( 'sha256' ).update( text.replace( /\r\n?/g, '\n' ), 'utf8' ).digest( 'base64' ) + "'";
}

const scripts = new Map();
const styles = new Map();
for ( const file of htmlFiles( site ) ) {
    const html = fs.readFileSync( file, 'utf8' );
    for ( const [ , attrs, text ] of html.matchAll( /<script\b([^>]*)>([\s\S]*?)<\/script>/gi ) ) {
        /* external scripts (src, or data-src for the cookie consent to load) and JSON-LD aren't run as inline scripts */
        if ( /\b(data-)?src\s*=/i.test( attrs ) || /type\s*=\s*["']?application\/ld\+json/i.test( attrs ) || ! text.trim() ) {
            continue;
        }
        scripts.set( source( text ), path.relative( site, file ) );
    }
    for ( const [ , text ] of html.matchAll( /<style\b[^>]*>([\s\S]*?)<\/style>/gi ) ) {
        if ( text.trim() ) {
            styles.set( source( text ), path.relative( site, file ) );
        }
    }
}

rules = rules.replace( / ?'inline-script-hashes'/g, scripts.size ? ' ' + [ ...scripts.keys() ].join( ' ' ) : '' )
             .replace( / ?'inline-style-hashes'/g, styles.size ? ' ' + [ ...styles.keys() ].join( ' ' ) : '' );
fs.writeFileSync( htaccess, rules );
console.log( 'csp-hashes: ' + scripts.size + ' inline script' + ( scripts.size === 1 ? '' : 's' ) + ' and ' +
    styles.size + ' inline style' + ( styles.size === 1 ? '' : 's' ) + ' hashed into ' + htaccess );
