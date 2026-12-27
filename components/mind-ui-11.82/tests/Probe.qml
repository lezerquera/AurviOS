// SPDX-License-Identifier: GPL-3.0-or-later
import QtQml
import "../com.leza.capsuleai/contents/ui/HomeVoice.js" as Voice
QtObject {
    function run(lang) {
        const es=lang==="es";
        const results=[
          [Voice.greeting(9,"Example User"), es?"Buenos días, Example.":"Good morning, Example."],
          [Voice.greeting(19,""), es?"Buenas noches.":"Good evening."],
          [Voice.describe({attention:false,fresh:false,observed:false}).headline, es?"Aún no tengo una lectura reciente.":"I don't have a recent reading yet."],
          [Voice.describe({attention:false,fresh:true,observed:true,enough:false}).summary, es?"Me quedan algunas comprobaciones pendientes.":"I still have a few checks pending."],
          [Voice.describe({attention:false,fresh:true,observed:true,enough:true,tracked:false}).headline,es?"He revisado tu equipo. Puedes estar tranquilo.":"I've checked your device. You can rest easy."],
          [Voice.updates(7,null).heading,es?"He encontrado 7 actualizaciones en la última consulta.":"I found 7 updates in the last check."],
          [Voice.updates(0,{stage:"verify"}).action,es?"Ver actualización en curso":"View update in progress"],
          [Voice.updates(0,{stage:"result"}).action,es?"Ver comprobante de actualización":"View update receipt"]
        ];
        for (let i=0;i<results.length;i++)
           if (results[i][0]!==results[i][1]) return "FAIL "+i+" got "+results[i][0]+" expected "+results[i][1];
        return "PASS CATALOG="+lang+" 8 assertions";
    }
}
