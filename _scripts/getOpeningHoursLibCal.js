/**
 * Gets the library opening hours from the LibCal API for this month and the
 * next five, and saves each month in _data/hours/<yyyymm>.json, for
 * updateOpeningHoursLibCal.js (npm run updateHours) to use.
 *
 * Needs LIBCAL_CLIENT_ID and LIBCAL_CLIENT_SECRET, in .env or the
 * environment. A month is only saved if LibCal returned its hours, so a
 * failure leaves the previous file in place; the exit status is 1 if
 * anything failed.
 */
const fs = require('fs');
const path = require('path');
require('dotenv').config( { path: path.resolve( __dirname, '../.env' ), quiet: true } );

const identityUrl = "https://leeds.libcal.com/1.1/oauth/token";
const hoursUrl = "https://leeds.libcal.com/1.1/hours/";
const libraryIDs = [7782,7784,7786,7783,7785,7790,7791];
const clientId = process.env.LIBCAL_CLIENT_ID;
const clientSecret = process.env.LIBCAL_CLIENT_SECRET;

async function GetOpeningHours() {
    if ( ! clientId || ! clientSecret ) {
        throw new Error( 'LIBCAL_CLIENT_ID and LIBCAL_CLIENT_SECRET need to be set in .env' );
    }
    const response = await fetch( identityUrl, {
        headers: {
            "Content-Type": "application/json",
            "Accept": "application/json"
        },
        method: "POST",
        body: JSON.stringify({
            client_id: clientId,
            client_secret: clientSecret,
            grant_type: 'client_credentials'
        })
    });
    const grant = await response.json().catch( () => ({}) );
    if ( ! response.ok || ! grant.access_token ) {
        throw new Error( 'LibCal login failed (' + response.status + '): ' + ( grant.error_description || grant.error || response.statusText ) );
    }

    let today = new Date();
    let failed = 0;
    for (let i  = 0; i < 6; i++ ) {
        let params = new URLSearchParams({
            from: getDateStr( new Date( today.getFullYear(), ( today.getMonth() + i ), 1 ) ),
            to: getDateStr ( new Date( today.getFullYear(), ( today.getMonth() + i + 1 ), 0 ) )
        });
        let url = hoursUrl + libraryIDs.join( ',' ) + '?' + params.toString();
        let filedate = new Date( today.getFullYear(), ( today.getMonth() + i ), 1 );
        let filename = "" + filedate.getFullYear() + ( '0' + ( filedate.getMonth() + 1 ) ).slice( -2 ) + ".json";
        try {
            const hoursquery = await fetch( url, {
                headers: {
                    "Authorization": "Bearer " + grant.access_token,
                    "Accept": "application/json"
                },
                method: "GET"
            });
            if ( ! hoursquery.ok ) {
                throw new Error( 'status ' + hoursquery.status );
            }
            const result = await hoursquery.json();
            /* an array with an entry for each library */
            if ( ! Array.isArray( result ) || ! result.length || ! result.every( l => l && l.lid && l.dates ) ) {
                throw new Error( "the response isn't a list of libraries' hours" );
            }
            fs.writeFileSync( path.resolve( __dirname, '../_data/hours/', filename ), JSON.stringify( result ) );
            console.log( 'Saved ' + filename );
        } catch ( error ) {
            failed++;
            console.error( 'Could not get the hours for ' + filename + ' (' + error.message + '), so the previous file was kept' );
        }
    }
    if ( failed ) {
        process.exitCode = 1;
    }
}

GetOpeningHours().catch( error => {
    console.error( error.message );
    process.exitCode = 1;
});

function getDateStr( d ) {
    let month = ( '0' + ( d.getMonth() + 1 ) ).slice( -2 );
    let day = ( '0' + d.getDate() ).slice( -2 );
    return d.getFullYear() + '-' + month + '-' + day;
}
